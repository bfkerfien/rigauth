#!/usr/bin/env node
'use strict';

// Seed finance owners and encrypt the existing SeAT refresh tokens for the finance worker.
// This reads only the three explicitly configured characters; it never prints credentials.
const crypto = require('node:crypto');
const mysql = require('mysql2/promise');

const TARGETS = ['Ipowimo', "Turaneau's Ghost", 'Miela Morgan'];
const CHAR_SCOPES = ['esi-wallet.read_character_wallet.v1', 'esi-assets.read_assets.v1'];
const CORP_SCOPES = ['esi-wallet.read_corporation_wallets.v1', 'esi-assets.read_corporation_assets.v1'];
const CORP_ID = Number(process.env.FIN_CORP_EVE_ID || 98843282);

function required(name) {
  const value = String(process.env[name] || '').trim();
  if (!value) throw new Error('Missing runtime setting: ' + name);
  return value;
}
function key() {
  const value = required('TOKEN_ENCRYPTION_KEY');
  if (!/^[a-f0-9]{64}$/i.test(value)) throw new Error('TOKEN_ENCRYPTION_KEY must be 64 hexadecimal characters');
  return Buffer.from(value, 'hex');
}
function encrypt(value) {
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', key(), iv);
  const ciphertext = Buffer.concat([cipher.update(value, 'utf8'), cipher.final()]);
  return [iv.toString('base64'), cipher.getAuthTag().toString('base64'), ciphertext.toString('base64')].join('.');
}
function parseScopes(value) {
  if (Array.isArray(value)) return value;
  try {
    const parsed = JSON.parse(String(value || '[]'));
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return String(value || '').split(/\s+/).filter(Boolean);
  }
}
async function main() {
  const db = await mysql.createConnection({
    host: required('FIN_DB_HOST'), port: Number(process.env.FIN_DB_PORT || 3306),
    database: required('FIN_DB_NAME'), user: required('FIN_DB_USER'),
    password: required('FIN_DB_PASSWORD'), connectTimeout: 10000
  });
  try {
    const placeholders = TARGETS.map(() => '?').join(',');
    const [rows] = await db.execute(`
      SELECT rt.character_id, rt.refresh_token, rt.scopes, ci.name AS display_name
      FROM refresh_tokens rt
      INNER JOIN character_infos ci ON ci.character_id = rt.character_id
      WHERE LOWER(ci.name) IN (${placeholders})
        AND rt.deleted_at IS NULL
      ORDER BY ci.name
    `, TARGETS.map(name => name.toLowerCase()));

    const byName = new Map(rows.map(row => [String(row.display_name).toLowerCase(), row]));
    const missing = TARGETS.filter(name => !byName.has(name.toLowerCase()));
    if (missing.length) throw new Error('These characters need an active SeAT ESI authorization: ' + missing.join(', '));
    if (rows.length !== 3) throw new Error('Expected exactly three distinct SeAT refresh-token rows for the configured characters');

    const owners = TARGETS.map(name => {
      const row = byName.get(name.toLowerCase());
      const scopes = parseScopes(row.scopes);
      const missingScopes = CHAR_SCOPES.filter(scope => !scopes.includes(scope));
      if (missingScopes.length) {
        throw new Error(name + ' is missing required SeAT scopes: ' + missingScopes.join(', ') + '. Re-authorize this character in SeAT with those scopes.');
      }
      return { id: Number(row.character_id), name: String(row.display_name), refresh: String(row.refresh_token), scopes };
    });
    if (owners.some(owner => !owner.refresh || owner.refresh === 'null')) {
      throw new Error('One or more SeAT character records have no refresh token');
    }
    const corpAuthorizer = owners.find(owner => CORP_SCOPES.every(scope => owner.scopes.includes(scope)));
    if (!corpAuthorizer) {
      throw new Error('None of the three configured characters has both corporation wallet and corporation asset scopes. Re-authorize one with: ' + CORP_SCOPES.join(', '));
    }

    await db.beginTransaction();
    try {
      // Make this exact three-character roster authoritative for the Finance worker.
      await db.execute("UPDATE fin_owners SET is_active = 0 WHERE owner_type = 'character'");
      await db.execute("UPDATE fin_owners SET is_active = 0 WHERE owner_type = 'corporation'");

      for (const owner of owners) {
        await db.execute(`
          INSERT INTO fin_owners(eve_id, owner_type, display_name, is_active, created_at, updated_at)
          VALUES(?, 'character', ?, 1, UTC_TIMESTAMP(), UTC_TIMESTAMP())
          ON DUPLICATE KEY UPDATE display_name = VALUES(display_name), is_active = 1, updated_at = UTC_TIMESTAMP()
        `, [owner.id, owner.name]);
        const [[saved]] = await db.execute(
          "SELECT id FROM fin_owners WHERE owner_type = 'character' AND eve_id = ?",
          [owner.id]
        );
        await db.execute(`
          INSERT INTO fin_oauth_credentials
            (owner_id, access_token_ciphertext, refresh_token_ciphertext, access_token_expires_at, scopes, revoked_at, created_at, updated_at)
          VALUES(?, NULL, ?, NULL, ?, NULL, UTC_TIMESTAMP(), UTC_TIMESTAMP())
          ON DUPLICATE KEY UPDATE
            access_token_ciphertext = NULL,
            refresh_token_ciphertext = VALUES(refresh_token_ciphertext),
            access_token_expires_at = NULL,
            scopes = VALUES(scopes),
            revoked_at = NULL,
            updated_at = UTC_TIMESTAMP()
        `, [saved.id, encrypt(owner.refresh), owner.scopes.join(' ')]);
      }

      await db.execute(`
        INSERT INTO fin_owners(eve_id, owner_type, display_name, is_active, created_at, updated_at)
        VALUES(?, 'corporation', ?, 1, UTC_TIMESTAMP(), UTC_TIMESTAMP())
        ON DUPLICATE KEY UPDATE display_name = VALUES(display_name), is_active = 1, updated_at = UTC_TIMESTAMP()
      `, [CORP_ID, 'Corporation ' + CORP_ID]);
      await db.commit();
    } catch (error) {
      await db.rollback();
      throw error;
    }

    console.log(JSON.stringify({
      ok: true,
      configuredCharacters: owners.map(owner => ({ name: owner.name, eveId: owner.id })),
      corporationEveId: CORP_ID,
      corporationAuthorizedBy: corpAuthorizer.name,
      tokenValuesPrinted: false
    }));
  } finally {
    await db.end();
  }
}
main().catch(error => {
  console.error('Potchven finance provisioning failed: ' + String(error.message || 'unknown error').replace(/[\\r\\n]/g, ' ').slice(0, 500));
  process.exitCode = 1;
});

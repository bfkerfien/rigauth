# SeAT-backed Potchven Finance synchronization

The finance worker uses the **existing SeAT EVE SSO application and the three existing SeAT character authorizations**. It does not need the old standalone Potchven Finance database, standalone app archive, or manually copied refresh tokens.

## First-time setup

1. Create the isolated finance tables by running `sudo bash ./install-finances-schema.sh` from `/opt/rigauth`. This backs up the SeAT database, drops only old `fin_*` tables, and recreates the clean finance schema. It does not alter SeAT users, character tokens, Asset Manager, or any non-finance table.
2. Ensure SeAT has active refresh-token records for **Ipowimo**, **Turaneau's Ghost**, and **Miela Morgan**.
3. Each character authorization must include `esi-wallet.read_character_wallet.v1` and `esi-assets.read_assets.v1`.
4. At least one of those three characters must also have `esi-wallet.read_corporation_wallets.v1` and `esi-assets.read_corporation_assets.v1`, and have the required in-game corporation roles.
5. Run `sudo bash ./deploy-finances-seat-sync.sh`.

The deploy script reads the EVE client ID, EVE client secret, and DB connection settings from the running SeAT front container. It creates a private encryption key if one does not already exist, then runs `finance-sync/bootstrap-finances-from-seat.js`. The bootstrap locates the three named characters in SeAT's `refresh_tokens` and `character_infos` tables, checks their scopes, seeds the three finance character owners and corporation owner EVE ID `98843282`, and encrypts the SeAT refresh tokens into `fin_oauth_credentials`. It never prints token values. The worker then performs the first live sync. The systemd timer is enabled only after provisioning and the first sync succeed.

No character IDs or refresh tokens need to be copied into an environment file. The private runtime file is `/etc/potchven-finances-seat-sync.env` (mode 0600).

## Re-provisioning after changing SeAT scopes

If a character is re-authorized in SeAT with new scopes, rerun:

```bash
sudo /usr/local/sbin/potchven-finance-sync --bootstrap-only
sudo /usr/local/sbin/potchven-finance-sync
```

The bootstrap intentionally refreshes the finance-side encrypted credentials from the current SeAT tokens. Do not run it concurrently with a scheduled finance sync.

## What it syncs

- Three active character owners: wallet balances, wallet journals, and assets.
- Corporation owner EVE ID `98843282`: wallet Division 1 balance and journal, Division 2 balance and journal (stored separately as `journal_division_2`), plus corporation assets filtered to `location_flag = CorpSAG3` across all corporation locations returned by ESI.
- Rotated EVE SSO refresh tokens are encrypted with AES-256-GCM and saved to `fin_oauth_credentials`.
- Wallet journals are upserted; wallet and asset snapshots are retained as history.
- Site payout reconciliation matches three 9,000,000 ISK corporate reward payouts within 120 seconds, creates site events, and creates SRP obligations for incomplete payout groups.
- Stopped ISK/hour sessions are recalculated during the 90-minute reconciliation window.

## Important rules

- Telemetry item type is **89219** and only corporation hangar flag **CorpSAG3** counts.
- 60 telemetry units represent one site; each unit is valued at 300,000 ISK.
- Site payouts are 3 × 9,000,000 ISK.
- Division 1 is the operating payout source. Division 2 is the SRP wallet. Division 3 is not treated as revenue.
- Character wallet expenses exclude corporation tax.
- The worker never prints tokens or secrets. Do not copy the private environment file or token ciphertext into chat.

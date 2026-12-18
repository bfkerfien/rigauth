<?php

namespace Triglavian\AssetManager\Console\Commands;

use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Mirrors the native Asset Manager ESI wallet journals into the legacy
 * Potchven Finance ledger. The source remains authoritative; this command is
 * safe to run repeatedly and never deletes Finance history.
 */
class SyncFinanceLedger extends Command
{
    protected $signature = 'assetmgr:sync-finance-ledger';
    protected $description = 'Synchronize Asset Manager wallet journals into the Potchven Finance ledger';

    public function handle(): int
    {
        $db = DB::connection();
        $schema = $db->getSchemaBuilder();

        foreach (['assetmgr_financial_records', 'fin_owners', 'fin_wallet_entries'] as $table) {
            if (!$schema->hasTable($table)) {
                $this->warn('Finance ledger sync skipped: required table ' . $table . ' is not present.');
                return self::SUCCESS;
            }
        }

        $targetColumns = $schema->getColumnListing('fin_wallet_entries');
        $target = array_fill_keys($targetColumns, true);
        $required = ['owner_id', 'source_type', 'occurred_at', 'reference_type', 'amount_isk'];
        foreach ($required as $column) {
            if (!isset($target[$column])) {
                $this->error('Finance ledger sync cannot run: fin_wallet_entries is missing required column ' . $column . '.');
                return self::FAILURE;
            }
        }

        $owners = $db->table('fin_owners')
            ->where('is_active', 1)
            ->get(['id', 'owner_type', 'eve_id'])
            ->keyBy(fn ($owner) => $owner->owner_type . ':' . $owner->eve_id);

        if ($owners->isEmpty()) {
            $this->warn('Finance ledger sync found no active Finance owners.');
            return self::SUCCESS;
        }

        $stableKey = null;
        foreach (['external_id', 'source_record_id', 'journal_id', 'entry_id'] as $candidate) {
            if (isset($target[$candidate])) {
                $stableKey = $candidate;
                break;
            }
        }

        $insertedOrUpdated = 0;
        $skipped = 0;
        $source = $db->table('assetmgr_financial_records')
            ->where(function ($query) {
                $query->where(function ($character) {
                    $character->where('owner_kind', 'character')->where('record_kind', 'wallet_journal');
                })->orWhere(function ($corporation) {
                    $corporation->where('owner_kind', 'corporation')->where('record_kind', 'corporation_wallet_journal');
                });
            })
            ->whereNotNull('record_at')
            ->whereNotNull('amount');

        $source->orderBy('id')->chunkById(500, function ($records) use (
            $db, $owners, $target, $stableKey, &$insertedOrUpdated, &$skipped
        ): void {
            foreach ($records as $record) {
                $ownerType = $record->owner_kind === 'character' ? 'character' : 'corporation';
                $eveOwnerId = (int) $record->owner_id;
                $owner = $owners->get($ownerType . ':' . $eveOwnerId);
                if (!$owner) {
                    $skipped++;
                    continue;
                }

                $division = $ownerType === 'corporation' ? (int) ($record->wallet_division ?? 0) : 0;
                if ($ownerType === 'corporation' && ($division < 1 || $division > 7)) {
                    $skipped++;
                    continue;
                }
                $sourceType = $ownerType === 'character'
                    ? 'journal'
                    : 'journal_division_' . $division;
                $amount = (float) $record->amount;
                $referenceType = strtolower((string) ($record->reference_type ?? ''));
                $description = trim((string) ($record->description ?: $record->reason));
                $values = [
                    'owner_id' => (int) $owner->id,
                    'source_type' => $sourceType,
                    'occurred_at' => $record->record_at,
                    'reference_type' => $record->reference_type,
                    'amount_isk' => $amount,
                ];

                if (isset($target['description'])) $values['description'] = $description !== '' ? $description : null;
                if (isset($target['is_operational_expense'])) {
                    // Character outflows are expenses except corporation tax.
                    $values['is_operational_expense'] = $ownerType === 'character'
                        && $amount < 0
                        && $referenceType !== 'corporation_tax';
                }
                if (isset($target['wallet_division']) && $ownerType === 'corporation') {
                    $values['wallet_division'] = $division;
                }
                if (isset($target['owner_type'])) $values['owner_type'] = $ownerType;
                if (isset($target['external_id'])) $values['external_id'] = (string) $record->external_id;
                if (isset($target['source_record_id'])) {
                    $values['source_record_id'] = (string) ($record->source_record_id ?: $record->external_id);
                }
                if (isset($target['journal_id'])) $values['journal_id'] = (string) ($record->source_record_id ?: $record->external_id);
                if (isset($target['entry_id'])) $values['entry_id'] = (string) ($record->source_record_id ?: $record->external_id);
                if (isset($target['record_id'])) $values['record_id'] = (string) ($record->source_record_id ?: $record->external_id);
                if (isset($target['updated_at'])) $values['updated_at'] = now();

                $identity = ['owner_id' => (int) $owner->id, 'source_type' => $sourceType];
                if ($stableKey !== null) {
                    $identity[$stableKey] = (string) ($record->source_record_id ?: $record->external_id);
                } else {
                    // Legacy installations without a source-ID column: use the
                    // journal's complete natural key to avoid duplicate inserts.
                    $identity['occurred_at'] = $record->record_at;
                    $identity['reference_type'] = $record->reference_type;
                    $identity['amount_isk'] = $amount;
                    if (isset($target['description'])) $identity['description'] = $values['description'];
                }

                $entries = $db->table('fin_wallet_entries')->where($identity);
                if ($entries->exists()) {
                    $entries->update($values);
                } else {
                    if (isset($target['created_at'])) $values['created_at'] = now();
                    $db->table('fin_wallet_entries')->insert($values);
                }
                $insertedOrUpdated++;
            }
        });

        $this->info('Finance ledger synchronized: ' . $insertedOrUpdated . ' journal record(s) processed; ' . $skipped . ' record(s) had no active Finance owner.');
        return self::SUCCESS;
    }
}

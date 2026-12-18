<?php

namespace Triglavian\AssetManager\Console\Commands;

use Illuminate\Console\Command;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

class ReconcileFinanceSessions extends Command
{
    protected $signature = 'assetmgr:reconcile-finance-sessions';
    protected $description = 'Reconcile recently stopped Potchven ISK/hour sessions against the current wallet ledger';

    public function handle(): int
    {
        foreach (['fin_isk_hour_sessions', 'fin_wallet_entries', 'fin_owners'] as $table) {
            if (!Schema::hasTable($table)) {
                $this->warn('Finance session reconciliation skipped: required table ' . $table . ' is missing.');
                return self::SUCCESS;
            }
        }

        $sessions = DB::table('fin_isk_hour_sessions')
            ->whereNotNull('stopped_at')
            ->where('stopped_at', '>=', now()->subMinutes(90))
            ->where('stopped_at', '<=', now())
            ->orderBy('id')
            ->get();

        $processed = 0;
        foreach ($sessions as $session) {
            $start = Carbon::parse($session->started_at);
            $stop = Carbon::parse($session->stopped_at);

            $payoutCount = (int) DB::table('fin_wallet_entries as e')
                ->join('fin_owners as o', 'o.id', '=', 'e.owner_id')
                ->where('o.owner_type', 'corporation')
                ->where('o.is_active', 1)
                ->where('e.source_type', 'journal_division_1')
                ->where('e.occurred_at', '>=', $start)
                ->where('e.occurred_at', '<=', $stop)
                ->where('e.reference_type', 'corporate_reward_payout')
                ->count();

            $characterExpenses = (float) DB::table('fin_wallet_entries as e')
                ->join('fin_owners as o', 'o.id', '=', 'e.owner_id')
                ->where('o.owner_type', 'character')
                ->where('o.is_active', 1)
                ->where('e.source_type', 'journal')
                ->where('e.occurred_at', '>=', $start)
                ->where('e.occurred_at', '<=', $stop)
                ->where('e.amount_isk', '<', 0)
                ->where('e.is_operational_expense', 1)
                ->where(function ($query): void {
                    $query->whereNull('e.reference_type')
                        ->orWhereRaw('LOWER(e.reference_type) <> ?', ['corporation_tax']);
                })
                ->sum(DB::raw('-e.amount_isk'));

            $telemetryUnits = (int) ($session->telemetry_units ?? 0);
            $telemetryValue = $telemetryUnits * 300000;
            $durationSeconds = max(1, (int) $start->diffInSeconds($stop));
            $corpTicksIsk = $payoutCount * 9000000;
            $netIsk = $corpTicksIsk + $telemetryValue - $characterExpenses;

            DB::table('fin_isk_hour_sessions')->where('id', $session->id)->update([
                'corp_ticks_count' => $payoutCount,
                'corp_ticks_isk' => $corpTicksIsk,
                'telemetry_value_isk' => $telemetryValue,
                'srp_expenses_isk' => 0,
                'character_expenses_isk' => $characterExpenses,
                'net_isk' => $netIsk,
                'duration_seconds' => $durationSeconds,
                'isk_per_hour' => $netIsk / ($durationSeconds / 3600),
                'updated_at' => now(),
            ]);
            $processed++;
        }

        $this->info('Reconciled ' . $processed . ' stopped ISK/hour session(s) within the 90-minute reconciliation window.');
        return self::SUCCESS;
    }
}

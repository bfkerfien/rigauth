<?php

namespace Triglavian\\AssetManager\\Console\\Commands;

use Illuminate\\Console\\Command;
use Illuminate\\Database\\Schema\\Blueprint;
use Illuminate\\Support\\Facades\\DB;
use Illuminate\\Support\\Facades\\Schema;
use RuntimeException;

/**
 * Imports the two planetary schematic JSONL exports from an extracted CCP SDE
 * directory into the legacy SeAT table names consumed by PlanetaryController.
 */
class ImportPlanetarySde extends Command
{
    protected $signature = 'assetmgr:import-planetary-sde {directory : Directory containing planetSchematics.jsonl and planetSchematicsTypeMap.jsonl}';
    protected $description = 'Import planetary schematic JSONL data into the SeAT database';

    public function handle(): int
    {
        $directory = rtrim((string) $this->argument('directory'), DIRECTORY_SEPARATOR);
        $schematicPath = $this->findFile($directory, ['planetSchematics.jsonl', 'planetSchematics.json']);
        $mapPath = $this->findFile($directory, ['planetSchematicsTypeMap.jsonl', 'planetSchematicsTypeMap.json']);

        if (!$schematicPath || !$mapPath) {
            $this->error('Could not find both planetSchematics and planetSchematicsTypeMap JSONL exports in: ' . $directory);
            return self::FAILURE;
        }

        try {
            $schematics = $this->readRows($schematicPath);
            $typeMap = $this->readRows($mapPath);
            $schematicRows = [];
            foreach ($schematics as $row) {
                $id = $this->value($row, ['schematicID', 'schematicId', 'schematic_id', 'id']);
                $name = $this->value($row, ['schematicName', 'schematic_name', 'name']);
                $cycle = $this->value($row, ['cycleTime', 'cycle_time', 'cycleSeconds']);
                if ($id === null || $name === null) continue;
                $schematicRows[] = [
                    'schematicID' => (int) $id,
                    'schematicName' => (string) $name,
                    'cycleTime' => $cycle === null ? 3600 : (int) $cycle,
                ];
            }

            $mapRows = [];
            foreach ($typeMap as $row) {
                $schematicId = $this->value($row, ['schematicID', 'schematicId', 'schematic_id']);
                $typeId = $this->value($row, ['typeID', 'typeId', 'type_id']);
                $quantity = $this->value($row, ['quantity', 'qty']);
                $isInput = $this->value($row, ['isInput', 'is_input']);
                if ($schematicId === null || $typeId === null || $quantity === null || $isInput === null) continue;
                $mapRows[] = [
                    'schematicID' => (int) $schematicId,
                    'typeID' => (int) $typeId,
                    'quantity' => (int) $quantity,
                    'isInput' => filter_var($isInput, FILTER_VALIDATE_BOOLEAN) ? 1 : 0,
                ];
            }

            if (!$schematicRows || !$mapRows) {
                throw new RuntimeException('The JSONL files were read, but no valid schematic or schematic type-map rows were recognized.');
            }

            $this->ensureTables();
            DB::transaction(function () use ($schematicRows, $mapRows): void {
                foreach (array_chunk($schematicRows, 500) as $chunk) {
                    DB::table('planetSchematics')->upsert($chunk, ['schematicID'], ['schematicName', 'cycleTime']);
                }
                foreach (array_chunk($mapRows, 1000) as $chunk) {
                    DB::table('planetSchematicsTypeMap')->upsert(
                        $chunk,
                        ['schematicID', 'typeID'],
                        ['quantity', 'isInput']
                    );
                }
            });

            $this->info('Imported/updated ' . count($schematicRows) . ' planetary schematics and ' . count($mapRows) . ' schematic type mappings.');
            return self::SUCCESS;
        } catch (\\Throwable $exception) {
            $this->error('Planetary SDE import failed: ' . $exception->getMessage());
            report($exception);
            return self::FAILURE;
        }
    }

    private function findFile(string $directory, array $names): ?string
    {
        if (!is_dir($directory)) return null;
        $wanted = array_fill_keys(array_map('strtolower', $names), true);
        $iterator = new \\RecursiveIteratorIterator(
            new \\RecursiveDirectoryIterator($directory, \\FilesystemIterator::SKIP_DOTS)
        );
        foreach ($iterator as $file) {
            if ($file->isFile() && isset($wanted[strtolower($file->getFilename())]) && $file->isReadable()) {
                return $file->getPathname();
            }
        }
        return null;
    }

    /** @return list<array<string, mixed>> */
    private function readRows(string $path): array
    {
        $rows = [];
        $handle = fopen($path, 'rb');
        if ($handle === false) throw new RuntimeException('Unable to open ' . basename($path));
        try {
            while (($line = fgets($handle)) !== false) {
                $line = trim($line);
                if ($line === '') continue;
                $decoded = json_decode($line, true, 512, JSON_THROW_ON_ERROR);
                if (is_array($decoded) && array_is_list($decoded)) {
                    foreach ($decoded as $row) if (is_array($row)) $rows[] = $row;
                } elseif (is_array($decoded)) {
                    $rows[] = $decoded;
                }
            }
        } finally {
            fclose($handle);
        }
        return $rows;
    }

    private function value(array $row, array $keys)
    {
        foreach ($keys as $key) {
            if (array_key_exists($key, $row)) return $row[$key];
        }
        return null;
    }

    private function ensureTables(): void
    {
        if (!Schema::hasTable('planetSchematics')) {
            Schema::create('planetSchematics', function (Blueprint $table): void {
                $table->unsignedInteger('schematicID')->primary();
                $table->string('schematicName', 255);
                $table->unsignedInteger('cycleTime')->default(3600);
            });
        }
        if (!Schema::hasTable('planetSchematicsTypeMap')) {
            Schema::create('planetSchematicsTypeMap', function (Blueprint $table): void {
                $table->unsignedInteger('schematicID');
                $table->unsignedInteger('typeID');
                $table->unsignedInteger('quantity');
                $table->boolean('isInput')->default(false);
                $table->primary(['schematicID', 'typeID']);
                $table->index('typeID');
            });
        }
    }
}

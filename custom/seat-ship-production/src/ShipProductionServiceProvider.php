<?php

namespace Triglavian\ShipProduction;

use Seat\Services\AbstractSeatPlugin;

class ShipProductionServiceProvider extends AbstractSeatPlugin
{
    public function register(): void
    {
        $this->mergeConfigFrom(__DIR__ . '/../config/package.sidebar.php', 'package.sidebar');
    }

    public function boot(): void
    {
        $this->loadRoutesFrom(__DIR__ . '/../routes/web.php');
        $this->loadViewsFrom(__DIR__ . '/../resources/views', 'ship-production');
    }

    public function getName(): string
    {
        return 'Triglavian Ship Production';
    }

    public function getPackageRepositoryUrl(): string
    {
        return 'https://github.com/bfkerfien/rigauth';
    }

    public function getPackagistPackageName(): string
    {
        return 'seat-ship-production';
    }

    public function getPackagistVendorName(): string
    {
        return 'triglavian';
    }
}

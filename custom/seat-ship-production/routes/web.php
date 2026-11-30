<?php

use Illuminate\Support\Facades\Route;
use Triglavian\ShipProduction\Http\Controllers\ShipProductionController;

Route::middleware(['web', 'auth', 'locale'])->group(function () {
    Route::get('/production/bustard', [ShipProductionController::class, 'bustard'])
        ->name('ship-production::production.bustard');
    Route::get('/production/crane', [ShipProductionController::class, 'crane'])
        ->name('ship-production::production.crane');
});

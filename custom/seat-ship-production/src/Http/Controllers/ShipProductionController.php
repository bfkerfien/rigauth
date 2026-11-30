<?php

namespace Triglavian\ShipProduction\Http\Controllers;

use Illuminate\Routing\Controller;
use Illuminate\View\View;

class ShipProductionController extends Controller
{
    public function bustard(): View
    {
        abort_unless(auth()->check(), 401);
        return view('ship-production::ship-tree', ['ship' => 'Bustard']);
    }

    public function crane(): View
    {
        abort_unless(auth()->check(), 401);
        return view('ship-production::ship-tree', ['ship' => 'Crane']);
    }
}

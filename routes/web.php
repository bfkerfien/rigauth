<?php
use App\Http\Controllers\EveSsoController;
use App\Http\Controllers\HomeController;
use Illuminate\Support\Facades\Route;
Route::get('/',HomeController::class)->name('home');
Route::get('/auth/eve', [EveSsoController::class,'redirect'])->name('auth.eve');
Route::get('/auth/eve/callback', [EveSsoController::class,'callback'])->name('auth.eve.callback');
Route::post('/logout',[EveSsoController::class,'logout'])->middleware('auth')->name('logout');

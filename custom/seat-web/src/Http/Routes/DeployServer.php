<?php

use Illuminate\\Support\\Facades\\Route;

Route::group(['prefix' => 'deploy-server'], function () {
    Route::get('/', 'DeployServerController@index')->name('seatcore::deploy-server.index');
    Route::post('/run', 'DeployServerController@run')->name('seatcore::deploy-server.run');
    Route::get('/status/{script}', 'DeployServerController@status')->name('seatcore::deploy-server.status');
});

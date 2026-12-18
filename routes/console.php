<?php
use Illuminate\Support\Facades\Artisan;
Artisan::command('rigauth:about',function():void{$this->line(config('app.name','Rigauth').' core runtime');})->purpose('Display Rigauth core runtime information');

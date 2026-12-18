<?php
namespace App\Http\Controllers;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\Auth;
class HomeController
{
    public function __invoke():Response
    {
        return response()->view('welcome',['applicationName'=>config('app.name','Rigauth'),'user'=>Auth::user()]);
    }
}

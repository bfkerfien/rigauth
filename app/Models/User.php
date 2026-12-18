<?php
namespace App\Models;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Notifications\Notifiable;
class User extends Authenticatable
{
    use Notifiable;
    protected $fillable=['character_id','character_name','character_owner_hash','access_token','refresh_token','token_expires_at','scopes','is_admin'];
    protected $hidden=['access_token','refresh_token','character_owner_hash','remember_token'];
    protected function casts():array
    {
        return ['character_id'=>'integer','character_owner_hash'=>'encrypted','access_token'=>'encrypted','refresh_token'=>'encrypted','token_expires_at'=>'datetime','scopes'=>'array','is_admin'=>'boolean','password'=>'hashed'];
    }
}

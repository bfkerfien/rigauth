<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;
return new class extends Migration {
 public function up():void {
  Schema::create('users',function(Blueprint $table):void {
   $table->id();$table->unsignedBigInteger('character_id')->unique();$table->string('character_name');$table->text('character_owner_hash');
   $table->text('access_token')->nullable();$table->text('refresh_token')->nullable();$table->timestamp('token_expires_at')->nullable();
   $table->json('scopes')->nullable();$table->boolean('is_admin')->default(false);$table->rememberToken();$table->timestamps();
  });
 }
 public function down():void {Schema::dropIfExists('users');}
};

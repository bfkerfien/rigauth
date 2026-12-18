<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * The fittings UI uses the fit_* schema. The original placeholder migration
 * created tc_* tables only, leaving every live fittings query without its tables.
 */
class CreateFittingsApplicationTables extends Migration
{
    public function up()
    {
        if (!Schema::hasTable('fit_fits')) {
            Schema::create('fit_fits', function (Blueprint $table) {
                $table->bigIncrements('id');
                $table->string('fit_name', 160);
                $table->string('ship_name', 255);
                $table->unsignedInteger('ship_type_id');
                $table->longText('fit_text')->nullable();
                $table->string('visibility', 16)->default('alliance');
                $table->unsignedBigInteger('created_by')->nullable();
                $table->timestamps();
                $table->index(['visibility', 'ship_name']);
                $table->index(['fit_name', 'ship_type_id']);
            });
        }

        if (!Schema::hasTable('fit_items')) {
            Schema::create('fit_items', function (Blueprint $table) {
                $table->bigIncrements('id');
                $table->unsignedBigInteger('fit_id');
                $table->unsignedInteger('type_id');
                $table->string('type_name', 255);
                $table->unsignedInteger('quantity_per_ship')->default(1);
                $table->boolean('is_hull')->default(false);
                $table->boolean('is_rig')->default(false);
                $table->boolean('is_consumable')->default(false);
                $table->index(['fit_id', 'type_id']);
            });
        }

        if (!Schema::hasTable('fit_categories')) {
            Schema::create('fit_categories', function (Blueprint $table) {
                $table->bigIncrements('id');
                $table->string('category_name', 120)->unique();
                $table->string('slug', 140)->unique();
                $table->string('description', 500)->nullable();
                $table->integer('sort_order')->default(0);
                $table->timestamps();
            });
        }

        if (!Schema::hasTable('fit_category_assignments')) {
            Schema::create('fit_category_assignments', function (Blueprint $table) {
                $table->unsignedBigInteger('fit_id');
                $table->unsignedBigInteger('category_id');
                $table->timestamp('assigned_at')->nullable();
                $table->unique(['fit_id', 'category_id']);
                $table->index('category_id');
            });
        }

        if (!Schema::hasTable('fit_doctrines')) {
            Schema::create('fit_doctrines', function (Blueprint $table) {
                $table->string('name', 120)->primary();
                $table->string('location_scope', 16)->default('both');
            });
        }

        if (!Schema::hasTable('fit_doctrine_assignments')) {
            Schema::create('fit_doctrine_assignments', function (Blueprint $table) {
                $table->bigIncrements('id');
                $table->unsignedBigInteger('fit_id');
                $table->string('doctrine', 120);
                $table->unique(['fit_id', 'doctrine']);
                $table->index('doctrine');
            });
        }

        if (!Schema::hasTable('fit_location_settings')) {
            Schema::create('fit_location_settings', function (Blueprint $table) {
                $table->string('location_type', 16)->primary();
                $table->unsignedBigInteger('station_id')->nullable();
                $table->string('station_name')->nullable();
                $table->unsignedBigInteger('system_id')->nullable();
                $table->string('system_name')->nullable();
                $table->unsignedBigInteger('updated_by')->nullable();
                $table->timestamp('updated_at')->nullable();
            });
        }

        if (!Schema::hasTable('fit_alliance_stations')) {
            Schema::create('fit_alliance_stations', function (Blueprint $table) {
                $table->bigIncrements('id');
                $table->string('location_type', 16);
                $table->unsignedBigInteger('station_id');
                $table->string('station_name');
                $table->unsignedBigInteger('system_id');
                $table->string('system_name');
                $table->unsignedBigInteger('added_by')->nullable();
                $table->unique(['location_type', 'station_id']);
            });
        }

        if (!Schema::hasTable('fit_character_doctrine_settings')) {
            Schema::create('fit_character_doctrine_settings', function (Blueprint $table) {
                $table->bigIncrements('id');
                $table->unsignedBigInteger('character_id');
                $table->string('location_type', 16);
                $table->unsignedBigInteger('owner_user_id')->nullable();
                $table->boolean('is_configured')->default(false);
                $table->timestamps();
                $table->unique(['character_id', 'location_type'], 'fit_char_doctrine_settings_unique');
            });
        }

        if (!Schema::hasTable('fit_character_doctrine_assignments')) {
            Schema::create('fit_character_doctrine_assignments', function (Blueprint $table) {
                $table->bigIncrements('id');
                $table->unsignedBigInteger('character_id');
                $table->string('location_type', 16);
                $table->string('doctrine', 120);
                $table->timestamp('created_at')->nullable();
                $table->unique(['character_id', 'location_type', 'doctrine'], 'fit_char_doctrine_unique');
                $table->index(['character_id', 'location_type']);
            });
        }

        if (!Schema::hasTable('fit_shopping_lists')) {
            Schema::create('fit_shopping_lists', function (Blueprint $table) {
                $table->bigIncrements('id');
                $table->string('list_name', 160);
                $table->string('list_type', 16);
                $table->unsignedBigInteger('owner_user_id');
                $table->unsignedBigInteger('station_id')->nullable();
                $table->string('station_name')->nullable();
                $table->unsignedBigInteger('system_id')->nullable();
                $table->string('system_name')->nullable();
                $table->text('notes')->nullable();
                $table->timestamps();
                $table->index(['owner_user_id', 'list_type']);
            });
        }

        if (!Schema::hasTable('fit_shopping_list_items')) {
            Schema::create('fit_shopping_list_items', function (Blueprint $table) {
                $table->bigIncrements('id');
                $table->unsignedBigInteger('shopping_list_id');
                $table->unsignedInteger('type_id')->nullable();
                $table->string('type_name', 255);
                $table->string('category', 24);
                $table->unsignedInteger('quantity')->default(1);
                $table->string('notes', 500)->nullable();
                $table->integer('sort_order')->default(0);
                $table->index(['shopping_list_id', 'category']);
            });
        }
    }

    public function down()
    {
        // Preserve user-created fittings data on rollback; these tables are
        // application data, not disposable cache tables.
    }
}

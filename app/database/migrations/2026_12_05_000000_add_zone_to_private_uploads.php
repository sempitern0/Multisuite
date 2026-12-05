<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Mis archivos «Mover a…»: a file moved into or out of a connected folder is stored again for its
 * new place (unencrypted for the service, encrypted otherwise). zone_pending marks the files still
 * to convert; zone_target is the connected folder they now belong to, null for an ordinary folder.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('private_uploads', function (Blueprint $table): void {
            $table->boolean('zone_pending')->default(false)->index();
            $table->string('zone_target', 32)->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('private_uploads', function (Blueprint $table): void {
            $table->dropColumn(['zone_pending', 'zone_target']);
        });
    }
};

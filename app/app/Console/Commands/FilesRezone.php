<?php

namespace App\Console\Commands;

use App\Models\PrivateUpload;
use App\Models\User;
use App\Models\UserFile;
use App\Services\Files\MediaLibrary;
use App\Services\Storage\PrivateUploads;
use Illuminate\Console\Command;
use RuntimeException;

/**
 * Files moved between a connected folder and an ordinary one that «Mover a…» left to convert:
 * stored again for their new place (PrivateUploads::rezone), then the person's connected
 * libraries are synced. A failure stays pending and is retried on the next run.
 */
class FilesRezone extends Command
{
    protected $signature = 'portal:files-rezone {--limit=50 : Archivos por pasada}';

    protected $description = 'Guarda de nuevo los archivos movidos entre carpetas conectadas y normales';

    public function handle(PrivateUploads $uploads, MediaLibrary $media): int
    {
        $keys = PrivateUpload::where('zone_pending', true)->orderBy('updated_at')->limit(max(1, (int) $this->option('limit')))->pluck('id');
        $users = [];
        $failed = 0;
        foreach ($keys as $key) {
            try {
                if ($uploads->rezone((string) $key)) {
                    $owner = UserFile::where('upload_id', $key)->value('user_id');
                    $users[(int) $owner] = true;
                }
            } catch (RuntimeException) {
                $failed++; // No paths or contents in the console: retried on the next run.
            }
        }
        foreach (array_keys($users) as $id) {
            $user = User::find($id);
            if ($user !== null) {
                $media->changed($user);
            }
        }
        $this->info(sprintf('%d archivos preparados, %d quedan para la siguiente pasada.', count($keys) - $failed, $failed));

        return self::SUCCESS;
    }
}

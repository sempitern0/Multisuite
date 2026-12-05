<?php

namespace Tests\Feature;

use App\Enums\Role;
use App\Models\Folder;
use App\Models\User;
use App\Models\UserFile;
use App\Models\UserStorageQuota;
use App\Services\Downloads\DownloadsAccess;
use App\Services\Downloads\StagedDownloads;
use App\Services\Files\PersonalFiles;
use App\Services\Storage\StorageReservations;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Str;
use Livewire\Livewire;
use Tests\Concerns\UsesPrivateStorage;
use Tests\TestCase;

/** Descargas (docs/DOWNLOADS.md): who may open MeTube and how its downloads reach Mis archivos. */
class DownloadsTest extends TestCase
{
    use RefreshDatabase;
    use UsesPrivateStorage;

    private string $staging;

    protected function setUp(): void
    {
        parent::setUp();
        $this->setUpPrivateStorage();
        $this->owner->role = Role::Owner->value;
        $this->owner->save();
        $this->staging = sys_get_temp_dir().'/multisuite-downloads-'.Str::uuid();
        mkdir($this->staging, 0700);
        config(['portal.services.downloads.enabled' => true, 'portal.services.downloads.url' => 'http://127.0.0.1:8084',
            'portal.downloads_staging_path' => $this->staging]);
    }

    protected function tearDown(): void
    {
        exec('rm -rf '.escapeshellarg($this->staging));
        $this->tearDownPrivateStorage();
        parent::tearDown();
    }

    private function launch(User $user): string
    {
        return $this->actingAs($user)->withSession([Auth::guard('web')->getName() => $user->id])
            ->get('/services/downloads')->assertOk()->assertViewIs('service-launch')->assertSee('http://127.0.0.1:8084/_multisuite/launch')->assertSee('Continuar a Descargas')->viewData('ticket');
    }

    public function test_only_active_administrators_open_it_and_the_gateway_session_follows_the_account(): void
    {
        $member = User::factory()->create(['role' => Role::Member->value]);
        $this->actingAs($member)->get('/services/downloads')->assertForbidden();
        $this->actingAs($member)->get(route('downloads.index'))->assertForbidden();

        $origin = rtrim((string) config('app.url'), '/');
        $ticket = $this->launch($this->owner);
        $this->post('/api/downloads/session', ['ticket' => $ticket], ['Origin' => 'https://foreign.test'])
            ->assertStatus(303)->assertHeader('Location', $origin.'/dashboard');
        $this->post('/api/downloads/session', ['ticket' => $ticket], ['Origin' => $origin])
            ->assertStatus(303)->assertHeader('Location', $origin.'/dashboard'); // The refused attempt used it.

        $ticket = $this->launch($this->owner);
        $response = $this->post('/api/downloads/session', ['ticket' => $ticket], ['Origin' => $origin])->assertStatus(303)->assertHeader('Location', '/');
        $cookie = collect($response->headers->getCookies())->firstWhere(fn ($c) => $c->getName() === DownloadsAccess::COOKIE);
        $this->assertNotNull($cookie);
        $this->assertTrue($cookie->isHttpOnly());
        $session = (string) $cookie->getValue();
        $this->assertMatchesRegularExpression('/^[A-Za-z0-9_-]+$/', $session);
        $this->post('/api/downloads/session', ['ticket' => $ticket], ['Origin' => $origin])->assertHeader('Location', $origin.'/dashboard');

        $check = fn (string $value) => $this->call('GET', '/api/downloads/check', server: ['HTTP_X_MULTISUITE_DOWNLOADS' => $value]);
        $check($session)->assertNoContent();
        $check('')->assertUnauthorized();
        $check(substr($session, 0, -4).'AAAA')->assertUnauthorized();

        $this->owner->password = 'otra-contraseña-nueva';
        $this->owner->save();
        $check($session)->assertUnauthorized(); // A new password ends every gateway session.
    }

    public function test_a_finished_download_is_saved_into_mis_archivos_with_quota_or_discarded(): void
    {
        mkdir($this->staging.'/.metube', 0700);
        file_put_contents($this->staging.'/.metube/queue', 'state');
        file_put_contents($this->staging.'/a medias.mp4.part', 'partial');
        $song = 'ID3'.str_repeat('a', 4000);
        file_put_contents($this->staging.'/cancion.mp3', $song);
        mkdir($this->staging.'/Lista', 0700);
        file_put_contents($this->staging.'/Lista/otra.mp3', 'ID3'.str_repeat('b', 900));
        symlink('/etc/hostname', $this->staging.'/enlace.mp3');

        $items = app(StagedDownloads::class)->all();
        $this->assertEqualsCanonicalizing(['cancion.mp3', 'otra.mp3'], array_column($items, 'name'), 'Hidden, partial and linked files are never offered.');
        $songId = collect($items)->firstWhere('name', 'cancion.mp3')['id'];
        $otherId = collect($items)->firstWhere('name', 'otra.mp3')['id'];

        $page = Livewire::actingAs($this->owner)->test('pages::admin.downloads')->assertSee('cancion.mp3')->assertSee('Lista / otra.mp3');
        $page->call('save', $songId)->assertHasNoErrors();
        $file = UserFile::where('user_id', $this->owner->id)->where('name', 'cancion.mp3')->firstOrFail();
        $this->assertSame(strlen($song), UserStorageQuota::findOrFail($this->owner->id)->used_bytes);
        $this->assertFileDoesNotExist($this->staging.'/cancion.mp3');
        $this->assertSame($song, $this->get(route('files.content', $file->id))->streamedContent());

        $page->call('save', 'f'.str_repeat('0', 31))->assertHasErrors('download');

        app(StorageReservations::class)->setUserQuota($this->owner, strlen($song) + 500); // Less than the next file.
        $page->call('save', $otherId)->assertHasErrors('download');
        $this->assertFileExists($this->staging.'/Lista/otra.mp3', 'Without space it stays staged.');
        $this->assertSame(strlen($song), UserStorageQuota::findOrFail($this->owner->id)->used_bytes);
        $this->assertSame(0, UserStorageQuota::findOrFail($this->owner->id)->reserved_bytes, 'Nothing stays reserved.');

        $page->call('discard', $otherId)->assertHasNoErrors();
        $this->assertFileDoesNotExist($this->staging.'/Lista/otra.mp3');
        $this->assertFileExists('/etc/hostname');
    }

    public function test_youtube_videos_go_to_videos_youtube_with_their_playlist_and_nothing_else_moves(): void
    {
        $video = "\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom\x00\x00\x00\x08free";
        foreach (['Youtube', 'Youtube/Mi lista', 'Vimeo'] as $dir) {
            mkdir($this->staging.'/'.$dir, 0700, true);
        }
        file_put_contents($this->staging.'/Youtube/Viaje.mp4', $video);
        file_put_contents($this->staging.'/Youtube/Mi lista/Capitulo.webm', "\x1a\x45\xdf\xa3".str_repeat("\0", 60));
        file_put_contents($this->staging.'/Youtube/Charla.m4a', 'audio');
        file_put_contents($this->staging.'/Vimeo/Corto.mp4', $video);
        file_put_contents($this->staging.'/cancion.mp3', 'ID3'.str_repeat('a', 100));
        $items = collect(app(StagedDownloads::class)->all())->keyBy('name');

        $path = fn (string $name): array => StagedDownloads::automaticPath($items[$name]);
        $this->assertSame(['YouTube'], $path('Viaje.mp4'));
        $this->assertSame(['YouTube', 'Mi lista'], $path('Capitulo.webm'));
        $this->assertSame([], $path('Charla.m4a'), 'Audio keeps the ordinary destination.');
        $this->assertSame([], $path('Corto.mp4'), 'Only YouTube is routed.');
        $this->assertSame([], $path('cancion.mp3'));

        $videos = $this->connectedVideos($this->owner);
        // An ordinary folder already called «youtube» inside Vídeos is reused, never duplicated.
        $existing = app(PersonalFiles::class)->createFolder($this->owner, $videos->id, 'youtube');

        Livewire::actingAs($this->owner)->test('pages::admin.downloads')->assertSet('folder', 'auto')
            ->assertSee('Vídeos › YouTube › Mi lista')->assertSee('Mis archivos (inicio)')
            ->set('folder', '')->assertDontSee('Vídeos › YouTube › Mi lista');

        $downloads = app(StagedDownloads::class);
        $listId = $downloads->automaticFolder($this->owner, $items['Capitulo.webm']['id']);
        $this->assertSame($listId, $downloads->automaticFolder($this->owner, $items['Capitulo.webm']['id']), 'Idempotent.');
        $list = Folder::findOrFail($listId);
        $this->assertSame(['Mi lista', $existing->id, $this->owner->id], [$list->name, $list->parent_id, $list->user_id]);
        $this->assertSame($existing->id, $downloads->automaticFolder($this->owner, $items['Viaje.mp4']['id']));
        $this->assertNull($downloads->automaticFolder($this->owner, $items['Corto.mp4']['id']));

        // Someone without a Vídeos folder of their own keeps the root; nobody writes into another's.
        $admin = User::factory()->create(['role' => Role::Admin->value]);
        $this->assertNull($downloads->automaticFolder($admin, $items['Viaje.mp4']['id']));
        $this->assertSame(0, Folder::where('user_id', $admin->id)->count());
        $theirs = $this->connectedVideos($admin);
        $this->assertSame($theirs->id, Folder::findOrFail($downloads->automaticFolder($admin, $items['Viaje.mp4']['id']))->parent_id);
        $this->assertSame(3, Folder::where('user_id', $this->owner->id)->count(), 'Vídeos, youtube and Mi lista only.');
    }

    private function connectedVideos(User $user): Folder
    {
        $folder = new Folder;
        $folder->user_id = $user->id;
        $folder->parent_id = null;
        $folder->name = 'Vídeos';
        $folder->media_link = 'videos';
        $folder->save();

        return $folder;
    }

    public function test_a_failed_save_can_be_retried_once_the_file_is_fixed(): void
    {
        $path = $this->staging.'/cancion.mp3';
        $size = 3000;
        file_put_contents($path, str_repeat("\0", $size)); // Not really audio: refused when verified.
        touch($path, 1_700_000_000);
        $id = app(StagedDownloads::class)->all()[0]['id'];
        $page = Livewire::actingAs($this->owner)->test('pages::admin.downloads');

        $page->call('save', $id)->assertHasErrors('download');
        $this->assertSame(0, UserStorageQuota::findOrFail($this->owner->id)->reserved_bytes, 'The refused attempt keeps nothing reserved.');
        $this->assertFileExists($path);

        // Same place, size and date: the same attempt key, whose upload was cancelled.
        file_put_contents($path, 'ID3'.str_repeat('a', $size - 3));
        touch($path, 1_700_000_000);
        clearstatcache();
        $page->call('save', $id)->assertHasNoErrors();
        $this->assertSame($size, UserStorageQuota::findOrFail($this->owner->id)->used_bytes);
        $this->assertSame(1, UserFile::where('user_files.user_id', $this->owner->id)->where('user_files.name', 'cancion.mp3')
            ->join('private_uploads', 'private_uploads.id', '=', 'user_files.upload_id')->where('private_uploads.state', 'ready')->count());
        $this->assertFileDoesNotExist($path);
    }
}

<?php

namespace Tests\Feature;

use App\Models\Folder;
use App\Models\User;
use App\Services\Files\PersonalFiles;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Livewire\Livewire;
use Tests\Concerns\UsesPrivateStorage;
use Tests\TestCase;

/** Mis archivos navigation: connected folders apart, the access panel and the service band. */
class FilesNavigationTest extends TestCase
{
    use RefreshDatabase, UsesPrivateStorage;

    protected function setUp(): void
    {
        parent::setUp();
        $this->setUpPrivateStorage();
    }

    protected function tearDown(): void
    {
        $this->tearDownPrivateStorage();
        parent::tearDown();
    }

    private function connected(User $user, string $link, string $name): Folder
    {
        $folder = new Folder;
        $folder->user_id = $user->id;
        $folder->parent_id = null;
        $folder->name = $name;
        $folder->media_link = $link;
        $folder->save();

        return $folder;
    }

    public function test_connected_folders_get_their_own_section_and_the_panel_lists_only_own_folders(): void
    {
        $member = User::factory()->create(['role' => 'member']);
        $music = $this->connected($member, 'music', 'Música');
        $files = app(PersonalFiles::class);
        $work = $files->createFolder($member, null, 'Trabajo');
        $files->createFolder($member, $work->id, 'Facturas 2026');
        $other = User::factory()->create(['role' => 'member']);
        $files->createFolder($other, null, 'Carpeta ajena');

        $root = Livewire::actingAs($member)->test('pages::files.index')
            ->assertSee('Conectadas con servicios')->assertSee('Tus carpetas y archivos')
            ->assertSee('Conectada con')->assertSee('Trabajo')->assertDontSee('Carpeta ajena');
        $navigation = $root->instance()->navigation;
        $this->assertSame(['Música'], array_column($navigation['connected'], 'name'));
        $this->assertSame(['Trabajo'], array_column($navigation['folders'], 'name'));
        $this->assertSame(['Facturas 2026'], array_column($navigation['folders'][0]['children'], 'name'));
        $this->assertFalse($navigation['folders'][0]['open'], 'Closed branches outside the current folder.');

        // Inside a subfolder its branch is open and it is the current entry.
        $facturas = Folder::where('user_id', $member->id)->where('name', 'Facturas 2026')->sole();
        $inside = Livewire::actingAs($member)->test('pages::files.index', ['folderId' => $facturas->id])->instance()->navigation;
        $this->assertTrue($inside['folders'][0]['open']);
        $this->assertTrue($inside['folders'][0]['children'][0]['current']);
        $this->assertStringContainsString((string) $facturas->id, $inside['folders'][0]['children'][0]['href']);

        // Searching lists results as before, without the separate section.
        Livewire::actingAs($member)->test('pages::files.index')->set('search', 'Trab')->assertDontSee('Conectadas con servicios');

        // A connected folder shows the band with the service; ordinary folders do not.
        Livewire::actingAs($member)->test('pages::files.index', ['folderId' => $music->id])
            ->assertSee('Lo que subas aquí aparece en «Mi música»')->assertSee(route('services.open', 'music'));
        Livewire::actingAs($member)->test('pages::files.index', ['folderId' => $work->id])->assertDontSee('Lo que subas aquí aparece en');
    }
}

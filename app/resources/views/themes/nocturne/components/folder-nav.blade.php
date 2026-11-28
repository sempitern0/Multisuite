@props(['label', 'home', 'homeCurrent' => false, 'connected' => [], 'folders' => []])
{{--
    Contract: access panel for a file tree. `home`: href of the root. `connected` and `folders`:
    lists of {name, href, icon, current, open, children} (children: same shape). Connected folders
    are listed apart; `folders` is shown as a tree with the current branch open. On narrow screens
    the content folds behind an «Ir a…» button.
--}}
<nav aria-label="{{ $label }}" x-data="{ open: false }" x-bind:data-open="open" {{ $attributes->merge(['class' => 'ui-folder-nav']) }}>
    <button type="button" class="ui-folder-nav-toggle" x-on:click="open = ! open" x-bind:aria-expanded="open.toString()">
        <x-ui::icon name="folder" /> Ir a…
    </button>
    <div class="ui-folder-nav-body">
        <a href="{{ $home }}" wire:navigate class="ui-folder-nav-link" @if ($homeCurrent) aria-current="page" @endif><x-ui::icon name="grid" /><span>Inicio</span></a>
        @if (count($connected) > 0)
            <p class="ui-folder-nav-title">Conectadas</p>
            <ul role="list" class="ui-folder-tree">
                @foreach ($connected as $item)
                    <li><a href="{{ $item['href'] }}" wire:navigate class="ui-folder-nav-link" @if ($item['current']) aria-current="page" @endif><x-ui::icon :name="$item['icon']" /><span>{{ $item['name'] }}</span></a></li>
                @endforeach
            </ul>
        @endif
        @if (count($folders) > 0)
            <p class="ui-folder-nav-title">Tus carpetas</p>
            <x-ui::folder-tree :items="$folders" />
        @endif
    </div>
</nav>

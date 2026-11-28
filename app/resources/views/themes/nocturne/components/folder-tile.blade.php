@props(['href', 'name', 'icon' => 'folder', 'service' => null, 'meta' => null])
{{--
    Contract: a folder linked to a service (Música, Vídeos…) inside x-ui::folder-tiles. Larger
    than an ordinary folder and with the service's background art (x-ui::tile-art), so it reads as
    a destination of its own. `service`: name of the service it feeds; `meta`: items and size.
--}}
<li class="ui-folder-tile-item">
    <a href="{{ $href }}" wire:navigate {{ $attributes->merge(['class' => 'ui-folder-tile']) }}>
        <x-ui::tile-art :name="$icon" />
        <span class="ui-tile-icon"><x-ui::icon :name="$icon" /></span>
        <span class="ui-folder-tile-name">{{ $name }}</span>
        @if ($service)<span class="ui-folder-tile-service">Conectada con {{ $service }}</span>@endif
        @if (filled($meta))<span class="ui-folder-tile-meta">{{ $meta }}</span>@endif
    </a>
</li>

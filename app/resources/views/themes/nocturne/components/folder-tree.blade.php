@props(['items'])
{{-- Contract: nested folder list for x-ui::folder-nav; items = {name, href, icon, current, open, children}. --}}
<ul role="list" {{ $attributes->merge(['class' => 'ui-folder-tree']) }}>
    @foreach ($items as $item)
        <li x-data="{ expanded: @js((bool) $item['open']) }">
            <span class="ui-folder-tree-row">
                @if (count($item['children']) > 0)
                    <button type="button" class="ui-folder-tree-toggle" x-on:click="expanded = ! expanded" x-bind:aria-expanded="expanded.toString()" aria-label="Subcarpetas de {{ $item['name'] }}">
                        <x-ui::icon name="chevron-right" />
                    </button>
                @else
                    <span class="ui-folder-tree-spacer" aria-hidden="true"></span>
                @endif
                <a href="{{ $item['href'] }}" wire:navigate class="ui-folder-nav-link" @if ($item['current']) aria-current="page" @endif><x-ui::icon :name="$item['icon']" /><span>{{ $item['name'] }}</span></a>
            </span>
            @if (count($item['children']) > 0)
                <div x-show="expanded" @unless ($item['open']) x-cloak @endunless>
                    <x-ui::folder-tree :items="$item['children']" />
                </div>
            @endif
        </li>
    @endforeach
</ul>

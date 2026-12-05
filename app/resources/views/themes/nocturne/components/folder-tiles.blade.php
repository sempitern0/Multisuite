@props(['label'])
{{-- Contract: group of x-ui::folder-tile (folders linked to a service), apart from ordinary folders. --}}
<ul aria-label="{{ $label }}" role="list" {{ $attributes->merge(['class' => 'ui-folder-tiles']) }}>{{ $slot }}</ul>

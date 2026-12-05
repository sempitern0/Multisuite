@props(['icon' => 'folder', 'service', 'href' => null])
{{--
    Contract: band under the page header of a folder linked to a service. Slot: what happens with
    the files here. `href` (optional) opens the service; pass it only when the server allows it.
--}}
<div role="note" {{ $attributes->merge(['class' => 'ui-service-band']) }}>
    <span class="ui-service-band-icon" aria-hidden="true"><x-ui::icon :name="$icon" /></span>
    <p class="ui-service-band-text"><strong>Conectada con {{ $service }}.</strong> {{ $slot }}</p>
    @if ($href)<x-ui::button variant="secondary" size="sm" :href="$href" icon-end="arrow-right">Abrir {{ $service }}</x-ui::button>@endif
</div>

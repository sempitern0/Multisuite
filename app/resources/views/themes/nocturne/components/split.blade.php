{{--
    Contract: navigation column (aside slot) beside the main content. Wide screens: the aside on
    the left, kept in view while scrolling. Narrow screens: the aside above, its content folded
    behind its own toggle (x-ui::folder-nav).
--}}
<div {{ $attributes->merge(['class' => 'ui-split']) }}>
    @isset($aside)<div class="ui-split-aside">{{ $aside }}</div>@endisset
    <div class="ui-split-main">{{ $slot }}</div>
</div>

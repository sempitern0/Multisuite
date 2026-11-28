// Shift + click on a checkbox inside [data-range-select] ticks or unticks every checkbox
// between it and the last one clicked, like a desktop file explorer. It only changes
// checked states and fires the usual events (Livewire wire:model picks them up); it
// never moves focus or selects page text.
const anchors = new WeakMap();

const boxesIn = (scope) => [...scope.querySelectorAll('input[type="checkbox"]:not(:disabled)')].filter((box) => box.offsetParent !== null);

// Shift + mousedown would otherwise select the text between the two clicks.
document.addEventListener('mousedown', (event) => {
    if (event.shiftKey && event.target instanceof HTMLInputElement && event.target.type === 'checkbox' && event.target.closest('[data-range-select]')) {
        event.preventDefault();
    }
});

document.addEventListener('click', (event) => {
    const box = event.target instanceof HTMLInputElement && event.target.type === 'checkbox' ? event.target : null;
    const scope = box?.closest('[data-range-select]');
    if (!box || !scope) {
        return;
    }
    const anchor = anchors.get(scope);
    anchors.set(scope, box);
    if (!event.shiftKey || !anchor || anchor === box || !scope.contains(anchor)) {
        return;
    }
    const boxes = boxesIn(scope);
    const [from, to] = [boxes.indexOf(anchor), boxes.indexOf(box)].sort((a, b) => a - b);
    if (from < 0) {
        return;
    }
    // The clicked box first: as soon as the others reach the model (wire:model / x-model),
    // Alpine re-applies every box's checked state from it, and would untick this one before
    // its own native change event arrives. Its later native event then finds it already there.
    const sync = (target) => {
        target.dispatchEvent(new Event('input', { bubbles: true }));
        target.dispatchEvent(new Event('change', { bubbles: true }));
    };
    sync(box);
    boxes.slice(from, to + 1).forEach((other) => {
        if (other !== box && other.checked !== box.checked) {
            other.checked = box.checked;
            sync(other);
        }
    });
});

// «Volver a Multisuite» in MeTube's own top bar, like the other services' gateways. MeTube is an
// Angular app that redraws its bar: the link is put back whenever the bar is rebuilt.
if (typeof document !== 'undefined' && window.top === window.self) {
    const link = document.createElement('a');
    link.className = 'ms-downloads-return';
    link.href = '/_multisuite/home';
    link.title = 'Volver a Multisuite';
    link.setAttribute('aria-label', link.title);
    const arrow = document.createElement('span');
    arrow.textContent = '←';
    arrow.setAttribute('aria-hidden', 'true');
    const label = document.createElement('span');
    label.className = 'ms-downloads-label';
    label.textContent = 'Multisuite';
    link.append(arrow, label);

    let pending = false;
    function place() {
        pending = false;
        // In the bar when MeTube shows one; otherwise floating, so it is never lost.
        const bar = document.querySelector('nav.navbar .container-fluid, nav.navbar');
        const target = bar || document.body;
        link.dataset.floating = bar ? 'false' : 'true';
        if (link.parentElement !== target) target.prepend(link);
    }
    new MutationObserver(() => {
        if (pending) return;
        pending = true;
        requestAnimationFrame(place);
    }).observe(document.documentElement, { childList: true, subtree: true });
    place();
}

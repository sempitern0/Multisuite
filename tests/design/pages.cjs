// UI check of portal pages in a real browser (disposable seeded portal on loopback, see
// .github/workflows/ui-check.yml): no serious accessibility findings (axe), no horizontal
// overflow on a phone, no browser errors, in light and dark. Prints a summary per page.
const puppeteer = require('puppeteer-core');
const base = 'http://127.0.0.1:8000';
const pages = (process.env.UI_PAGES || '/dashboard').split(',');
// Optional "route=text" pairs: the page must show that text (proves the checked state rendered).
const expected = Object.fromEntries((process.env.UI_EXPECT || '').split('|').filter(Boolean).map(pair => pair.split('=')));

// Shift + click range selection (resources/js/range-select.js) on real Livewire checkboxes: five
// boxes bound with wire:model="selectedFiles" are added to the Mis archivos component; the first
// click and a Shift + click on the fourth must leave 1-4 ticked, in the page and in the model.
async function rangeSelect(page, failures) {
    const ready = await page.evaluate(() => {
        const root = [...document.querySelectorAll('[wire\\:id]')].find(el => Array.isArray(window.Livewire.find(el.getAttribute('wire:id'))?.selectedFiles));
        if (!root) return false;
        const fixture = document.createElement('div');
        fixture.id = 'range-fixture';
        fixture.setAttribute('data-range-select', '');
        fixture.innerHTML = [1, 2, 3, 4, 5].map(n => '<input type="checkbox" id="range-' + n + '" value="90' + n + '" wire:model="selectedFiles">').join('');
        root.prepend(fixture);
        return true;
    });
    if (!ready) { failures.push('/files: Mis archivos component not found for the range check'); return; }
    // Alpine binds wire:model on added nodes asynchronously; a click before that would be undone
    // when the binding applies the model. Wait for the binding (Alpine's x-model marker) itself.
    const bound = await page.waitForFunction(() => [1, 2, 3, 4, 5].every(n => document.getElementById('range-' + n)?._x_model), {timeout: 5000}).then(() => true, () => false);
    if (!bound) {
        failures.push('/files: wire:model never bound to the range fixture');
        await page.evaluate(() => document.getElementById('range-fixture').remove());
        return;
    }
    const state = () => page.evaluate(() => {
        const root = document.getElementById('range-fixture').closest('[wire\\:id]');
        return {
            boxes: [1, 2, 3, 4, 5].map(n => document.getElementById('range-' + n).checked),
            model: [...window.Livewire.find(root.getAttribute('wire:id')).selectedFiles].map(String).sort(),
        };
    });
    await page.click('#range-1');
    await new Promise(resolve => setTimeout(resolve, 150));
    if (!(await state()).model.includes('901')) {
        // Diagnose: what sits on top of the box where Chrome clicked, and what the page holds.
        const why = await page.evaluate(() => {
            const box = document.getElementById('range-1');
            const r = box.getBoundingClientRect();
            const top = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2);
            return {checked: box.checked, rect: [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)],
                top: top ? top.tagName.toLowerCase() + '#' + top.id + '.' + [...top.classList].join('.') : null, scrollY};
        });
        failures.push('/files: range fixture not bound to wire:model ' + JSON.stringify(why));
        await page.evaluate(() => document.getElementById('range-fixture').remove());
        return;
    }
    await page.keyboard.down('Shift');
    await page.click('#range-4');
    await page.keyboard.up('Shift');
    await new Promise(resolve => setTimeout(resolve, 300));
    const after = await state();
    const expected = JSON.stringify([true, true, true, true, false]);
    console.log('/files Shift + click range: boxes ' + JSON.stringify(after.boxes) + ', model ' + JSON.stringify(after.model));
    if (JSON.stringify(after.boxes) !== expected || JSON.stringify(after.model) !== JSON.stringify(['901', '902', '903', '904'])) {
        failures.push('/files: Shift + click must tick the clicked box and every one between (got ' + JSON.stringify(after) + ')');
    }
    await page.evaluate(() => {
        const fixture = document.getElementById('range-fixture');
        window.Livewire.find(fixture.closest('[wire\\:id]').getAttribute('wire:id')).selectedFiles = [];
        fixture.remove();
    });
}

(async () => {
    const browser = await puppeteer.launch({executablePath: '/usr/bin/google-chrome', args: ['--no-sandbox']});
    const failures = [];
    try {
        const page = await browser.newPage();
        const errors = [];
        page.on('pageerror', error => errors.push(error.message));
        page.on('console', message => { if (message.type() === 'error' && !/net::ERR_FAILED|Failed to load resource/.test(message.text())) errors.push(message.text()); });
        // Service gateways are not running here: answer them with 204 so the browser stays on the
        // portal page (a launch page submits itself to its gateway).
        await page.setRequestInterception(true);
        page.on('request', request => new URL(request.url()).origin === base ? request.continue() : request.respond({status: 204, body: ''}));

        await page.goto(base + '/login', {waitUntil: 'networkidle2'});
        await page.type('input[name=email]', 'test@example.com');
        await page.type('input[name=password]', 'password');
        await Promise.all([page.waitForNavigation(), page.click('[data-test=login-button]')]);

        for (const route of pages) {
            await page.goto(base + route, {waitUntil: 'networkidle2'}).catch(() => {});
            const path = new URL(page.url()).pathname;
            if (path !== route) failures.push(route + ': redirected to ' + path);
            if (expected[route] && !(await page.evaluate(() => document.body.innerText)).includes(expected[route])) {
                failures.push(route + ': missing «' + expected[route] + '»');
            }
            if (route === '/files') {
                await page.setViewport({width: 1280, height: 860});
                await rangeSelect(page, failures);
            }
            for (const width of [360, 1280]) {
                await page.setViewport({width, height: 860});
                for (const scheme of ['light', 'dark']) {
                    errors.length = 0;
                    await page.emulateMediaFeatures([{name: 'prefers-color-scheme', value: scheme}, {name: 'prefers-reduced-motion', value: 'reduce'}]);
                    await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
                    const overflow = await page.evaluate(() => {
                        const wide = [...document.querySelectorAll('body *')].filter(el => el.getBoundingClientRect().right > innerWidth + 1 && getComputedStyle(el).position !== 'fixed' && !el.closest('[aria-hidden=true], .ui-table-scroll, table'));
                        return {page: document.documentElement.scrollWidth > innerWidth + 1, examples: wide.slice(0, 3).map(el => el.tagName.toLowerCase() + '.' + [...el.classList].join('.'))};
                    });
                    await page.addScriptTag({path: require.resolve('axe-core/axe.min.js')});
                    const findings = await page.evaluate(async () => (await axe.run()).violations
                        .filter(v => v.impact === 'critical' || v.impact === 'serious' || v.id === 'color-contrast')
                        .map(v => v.id + ' (' + v.impact + '): ' + v.nodes.slice(0, 2).map(n => n.target.join(' ')).join(' | ')));
                    const label = route + ' ' + width + 'px ' + scheme;
                    console.log(label + ': axe ' + findings.length + ', overflow ' + (overflow.page ? 'YES ' + overflow.examples.join(', ') : 'no') + ', errors ' + errors.length);
                    findings.forEach(f => failures.push(label + ': ' + f));
                    if (overflow.page) failures.push(label + ': horizontal overflow ' + overflow.examples.join(', '));
                    errors.forEach(e => failures.push(label + ': browser error ' + e));
                }
            }
        }
    } finally {
        await browser.close();
    }
    if (failures.length) {
        console.error('UI check failed:\n' + failures.join('\n'));
        process.exit(1);
    }
    console.log('PASS UI check: ' + pages.join(', '));
})().catch(error => { console.error(error); process.exit(1); });

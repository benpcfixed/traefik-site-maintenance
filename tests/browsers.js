// Banner, popup, countdown and page in the three browser engines (Chromium, Firefox, WebKit).
// Run by browsers.sh inside the official Playwright image.
const {chromium, firefox, webkit} = require('playwright');
const [end, shots] = [Number(process.env.END), process.env.SHOTS];
let failed = 0;
const check = (what, good) => { console.log((good ? 'ok    ' : 'FAIL  ') + what); if (!good) failed++; };

async function run(type) {
    const n = type.name() + ': ';
    const browser = await type.launch();
    const page = await browser.newPage({viewport: {width: 360, height: 640}});
    const errors = [];
    let shooting = false; // Playwright itself adds a <style> to take a screenshot
    const shot = async (name) => {
        shooting = true;
        await page.screenshot({path: `${shots}/${type.name()}-${name}.png`});
        shooting = false;
    };
    page.on('console', (m) => { if (shooting) return; if (m.type() === 'error' || /Content.Security/i.test(m.text())) errors.push(m.text()); });
    const url = 'http://shop.example.test:8000/';
    const left = () => page.evaluate(() => {
        const s = getComputedStyle(document.querySelector('#tm-banner .tm-count'));
        return Number(s.getPropertyValue('--tm-m')) * 60 + Number(s.getPropertyValue('--tm-s'));
    });
    const exact = async () => Math.abs(await left() - (end - Date.now() / 1000)) <= 1.6;
    const fits = (inside) => page.evaluate((sel) => [...document.querySelectorAll(sel)]
        .every((e) => e.getBoundingClientRect().right <= innerWidth && e.getBoundingClientRect().left >= 0), inside);

    await page.goto(url);
    check(n + 'banner and popup visible', await page.isVisible('#tm-banner') && await page.isVisible('#tm-popup'));
    check(n + 'countdown exact', await exact());
    check(n + 'countdown displayed', await page.evaluate(() => {
        const e = document.querySelector('#tm-banner .tm-count');
        return e.getBoundingClientRect().width > 25 && /counter/.test(getComputedStyle(e, '::after').content);
    }));
    check(n + 'banner and popup fit in 360 px', await fits('#tm-banner, #tm-banner *, #tm-popup *'));
    await shot('popup');
    const before = await left();
    await page.waitForTimeout(3000);
    const spent = before - await left();
    check(n + 'countdown runs by itself (' + spent + ' s)', spent >= 2 && spent <= 4);
    await page.click('#tm-popup label');
    check(n + 'popup closed', !await page.isVisible('#tm-popup'));
    await page.reload();
    check(n + 'popup shown once', await page.isVisible('#tm-banner') && await page.locator('#tm-popup').count() === 0);
    check(n + 'countdown exact after reload', await exact());
    await shot('banner');
    await page.focus('#tm-hide');
    await page.keyboard.press('Space');
    check(n + 'banner hidden with the keyboard', !await page.isVisible('#tm-banner'));
    await page.emulateMedia({reducedMotion: 'reduce'});
    await page.reload();
    check(n + 'countdown exact with reduced motion', await exact());

    const answer = await page.goto('http://admin.example.test:8000/x');
    check(n + 'maintenance page, 503', answer.status() === 503 && await page.isVisible('h1'));
    check(n + 'maintenance page styled', await page.evaluate(() => getComputedStyle(document.querySelector('main')).textAlign) === 'center');
    check(n + 'maintenance page fits in 360 px', await fits('body *'));
    await shot('page');
    const csp = errors.filter((e) => !/503/.test(e));
    check(n + 'nothing blocked by the CSP ' + csp.join(' '), csp.length === 0);
    await browser.close();
}

(async () => {
    for (const type of [chromium, firefox, webkit]) await run(type);
    process.exit(failed ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });

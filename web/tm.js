// traefik-site-maintenance - nginx (njs) handlers. Runs in nginx, never in the browser.
import fs from 'fs';

const KEY = /^[a-z0-9_-]{1,100}$/;
const DATA = '/etc/tm/data/';
const PAGE_CSP = "default-src 'none'; style-src 'self'; img-src 'self'; form-action 'none'; " +
    "frame-ancestors 'none'; base-uri 'none'";

// The application key is set by Traefik (headers middleware), which overwrites whatever the
// visitor may have sent. It is validated anyway: it ends up in a file name.
function read(prefix, key) {
    if (!key || !KEY.test(key)) {
        return null;
    }
    try {
        return fs.readFileSync(DATA + prefix + key, 'utf8').split('\n');
    } catch (e) {
        return null;
    }
}

function now() {
    return Math.floor(Date.now() / 1000);
}

// Warning state: line 1 = end (epoch), line 2 = banner, line 3 = popup.
function warning(r) {
    const dest = r.headersIn['Sec-Fetch-Dest'];
    if (dest && dest !== 'document') {
        return null;                    // iframe, fetch()... : no banner
    }
    const key = r.headersIn['X-Tm-App'];
    const lines = read('warning-', key);
    if (!lines) {
        return null;
    }
    const seen = r.variables['cookie_tm_seen_' + key.replace(/-/g, '_')];
    return {key: key, end: lines[0], banner: lines[1], popup: lines[2],
            showPopup: seen !== lines[0] && Number(lines[0]) > now()};
}

function inject(r) {
    const w = warning(r);
    if (!w) {
        return '';
    }
    return w.banner + (w.showPopup ? w.popup : '');
}

// The popup is shown once per warning: the cookie holds the end of the warning.
function cookie(r) {
    const type = r.variables.upstream_http_content_type || '';
    if (type.toLowerCase().indexOf('text/html') !== 0) {
        return '';
    }
    const w = warning(r);
    if (!w || !w.showPopup) {
        return '';
    }
    const secure = r.headersIn['X-Forwarded-Proto'] === 'https' ? '; Secure' : '';
    return 'tm_seen_' + w.key.replace(/-/g, '_') + '=' + w.end +
        '; Path=/; Max-Age=604800; HttpOnly; SameSite=Lax' + secure;
}

// Live countdown without any script in the browser: the remaining time is computed here,
// when the style sheet is requested, then animated by CSS.
// --tm-ok stays undefined in browsers without @property: the countdown is then hidden and
// only the time of day is displayed.
function countdown(r) {
    const end = r.args.f;
    if (!/^[0-9]{10}$/.test(end || '')) {
        r.return(404);
        return;
    }
    const n = Math.min(Math.max(0, Number(end) - now()), 604800);
    const pad = 'decimal-leading-zero';
    let css = '';
    ['ok', 't', 'h', 'm', 's'].forEach(function(name) {
        css += '@property --tm-' + name + '{syntax:"<integer>";inherits:true;initial-value:' +
            (name === 'ok' ? 1 : 0) + '}\n';
    });
    css += '.tm-left{font-size:calc(var(--tm-ok,0)*1em)!important}\n';
    if (n > 0) {
        css += '@keyframes tm-left{from{--tm-t:' + n + '}to{--tm-t:0}}\n' +
            '.tm-count{--tm-t:' + n + ';animation:tm-left ' + n + 's steps(' + n + ',end) forwards!important}\n';
    }
    // calc() results are rounded to the nearest integer: "- .5" turns that into a floor.
    if (n >= 3600) {
        css += '.tm-count{--tm-h:calc(var(--tm-t)/3600 - .49986);' +
            '--tm-m:calc((var(--tm-t) - var(--tm-h)*3600)/60 - .4917);' +
            '--tm-s:calc(var(--tm-t) - var(--tm-h)*3600 - var(--tm-m)*60)}\n' +
            '.tm-count::after{counter-reset:h var(--tm-h) m var(--tm-m) s var(--tm-s);' +
            'content:counter(h,' + pad + ') ":" counter(m,' + pad + ') ":" counter(s,' + pad + ')}\n';
    } else {
        css += '.tm-count{--tm-m:calc(var(--tm-t)/60 - .4917);' +
            '--tm-s:calc(var(--tm-t) - var(--tm-m)*60)}\n' +
            '.tm-count::after{counter-reset:m var(--tm-m) s var(--tm-s);' +
            'content:counter(m,' + pad + ') ":" counter(s,' + pad + ')}\n';
    }
    r.headersOut['Content-Type'] = 'text/css; charset=utf-8';
    r.headersOut['Cache-Control'] = 'no-store';
    r.headersOut['X-Content-Type-Options'] = 'nosniff';
    r.return(200, css);
}

function send(r, status, key) {
    // Page file: line 1 = expected return (epoch, or empty), then the HTML.
    const lines = read('page-', key) || read('page-', '_auto') || ['', '<h1>503</h1>'];
    const back = Number(lines[0]) - now();
    r.headersOut['Retry-After'] = String(lines[0] && back > 0 ? back : 600);
    r.headersOut['Cache-Control'] = 'no-store';
    r.headersOut['Content-Security-Policy'] = PAGE_CSP;
    r.headersOut['X-Content-Type-Options'] = 'nosniff';
    r.headersOut['X-Robots-Tag'] = 'noindex';
    r.headersOut['X-Tm'] = status === 503 ? 'page' : 'auto';
    r.headersOut['Vary'] = 'Accept';
    if ((r.headersIn['Accept'] || '').indexOf('text/html') === -1) {
        r.headersOut['Content-Type'] = 'application/json';
        r.return(status, '{"error":"maintenance"}\n');
        return;
    }
    r.headersOut['Content-Type'] = 'text/html; charset=utf-8';
    r.return(status, lines.slice(1).join('\n'));
}

function page(r) {
    send(r, 503, r.headersIn['X-Tm-App']);
}

// Called by the Traefik "errors" middleware, which keeps the original status (502, 504).
function auto(r) {
    send(r, 200, '_auto');
}

export default {inject, cookie, countdown, page, auto};

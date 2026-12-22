// Fake application: strict CSP like a hardened site, echoes what it receives.
function app(r) {
    const seen = JSON.stringify({ip: r.headersIn['X-Forwarded-For'], proto: r.headersIn['X-Forwarded-Proto'],
        host: r.headersIn['Host'], uri: r.variables.request_uri, method: r.method, peer: r.remoteAddress,
        key: r.headersIn['X-Tm-App'], auth: r.headersIn['X-Auth'], size: r.requestText ? r.requestText.length : 0});
    r.headersOut['Content-Security-Policy'] = "default-src 'none'; style-src 'self'; img-src 'self'; " +
        "form-action 'self'; frame-ancestors 'none'; base-uri 'none'";
    r.headersOut['Cache-Control'] = 'max-age=60';
    if (r.uri === '/api') {
        r.headersOut['Content-Type'] = 'application/json';
        r.return(200, seen);
        return;
    }
    r.headersOut['Content-Type'] = 'text/html; charset=utf-8';
    r.return(200, '<!DOCTYPE html><html><head><title>App</title></head><body><h1>App</h1><pre>' + seen + '</pre></body></html>');
}
export default {app};

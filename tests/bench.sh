#!/bin/bash
# Test bench: a real Traefik (HTTP and HTTPS entry points) and a fake
# application, on a private Docker network. Sourced by run.sh.
NET=tm-test
SUBNET=172.31.99
TRAEFIK_IMAGE="${TRAEFIK_IMAGE:-traefik:v3.8.1}"
B=/tmp/tm-bench
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(dirname "$HERE")"
export T="$B/install"

bench_down() {
    docker rm -f tm-traefik tm-app maintenance-relay maintenance-page tm-varnish >/dev/null 2>&1
    docker network rm $NET >/dev/null 2>&1
    rm -rf "$B"
}

bench_up() {
    bench_down
    mkdir -p "$B"/{dynamic,certs}
    docker network create --internal --subnet $SUBNET.0/24 $NET >/dev/null || return 1
    openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=test -addext "subjectAltName=DNS:*.example.test" \
        -keyout "$B/certs/k.pem" -out "$B/certs/c.pem" 2>/dev/null
    chmod 644 "$B/certs/k.pem"
    local ep
    {
        echo "entryPoints:"
        for ep in web:8000 websecure:8443; do
            printf '  %s:\n    address: ":%s"\n    forwardedHeaders:\n      trustedIPs: ["%s.1/32", "%s.253/32"]\n      notAppendXForwardedFor: true\n' \
                "${ep%:*}" "${ep#*:}" $SUBNET $SUBNET
            printf '    http:\n      middlewares: [base@file, maintenance-auto@file]\n'
        done
        printf 'api: {insecure: true}\nproviders:\n  file: {directory: /dynamic, watch: true}\n'
    } > "$B/traefik.yml"
    cat > "$B/dynamic/sites.yml" << 'EOF'
tls:
  stores: {default: {defaultCertificate: {certFile: /certs/c.pem, keyFile: /certs/k.pem}}}
http:
  middlewares:
    base: {headers: {contentTypeNosniff: true}}
    login: {headers: {customRequestHeaders: {X-Auth: "done-by-traefik"}}}
  routers:
    shop: {rule: "Host(`shop.example.test`)", service: app, priority: 1000, middlewares: [login]}
    shopapi: {rule: "Host(`shopapi.example.test`)", service: app}
    admin: {rule: "Host(`admin.example.test`)", service: app}
    secure: {rule: "Host(`secure.example.test`)", service: app, entryPoints: [websecure], tls: {}}
    prefix: {rule: "Host(`apps.example.test`) && PathPrefix(`/App`)", service: app}
    prefix2: {rule: "Host(`apps.example.test`) && PathPrefix(`/Application`)", service: app}
    broken: {rule: "Host(`broken.example.test`)", service: broken}
    undeclared: {rule: "Host(`undeclared.example.test`)", service: app}
  services:
    app: {loadBalancer: {servers: [{url: "http://tm-app:80"}]}}
    broken: {loadBalancer: {servers: [{url: "http://tm-app:81"}]}}
EOF
    docker run -d --name tm-app --network $NET -v "$HERE:/t:ro" --entrypoint nginx "$NGINX_IMAGE" \
        -c /t/app.conf -g "daemon off;" >/dev/null
    docker run -d --name tm-traefik --network $NET --ip $SUBNET.254 -v "$B/traefik.yml:/etc/traefik/traefik.yml:ro" \
        -v "$B/dynamic:/dynamic:ro" -v "$B/certs:/certs:ro" "$TRAEFIK_IMAGE" >/dev/null
}

# Settings of the bench, on top of maintenance.conf.
setting() { local v="${2//&/\\&}"; sed -i "s|^$1=.*|$1=\"$v\"|" "$T/maintenance.conf"; }

bench_install() {
    "$SRC/install.sh" --yes --lang en --target "$T" --traefik-config-dir "$B/dynamic" --network $NET \
        --relay-ip $SUBNET.253 --relay-url http://tm-traefik:8000 >/dev/null || return 1
    setting TM_TRAEFIK_STATIC_FILE "$B/traefik.yml"
    setting TM_TRAEFIK_IP "$SUBNET.254"
    setting TM_ENTRYPOINTS web
    setting TM_TLS no
    setting TM_AUTO_PAGE yes
    setting TM_CLIENT_IP_HEADER Cf-Connecting-Ip
    setting TM_BYPASS_IPS 203.0.113.5
    setting TM_LOG_DIR "$B/log"
    setting TM_ORG_NAME "Org & Co"
    setting TM_SUPPORT_EMAIL help@example.test
    echo 'prod|Production|example.test|' > "$T/envs.conf"
    cat > "$T/apps.conf" << 'EOF'
shop|shop.{domain}|Shop <1>|group=shop
shopapi|shopapi.{domain}|Shop API|group=shop;grace=yes
admin|admin.{domain}|Administration|
pfx|apps.{domain}/App|Prefix|
EOF
}

# Request from the host, as a trusted proxy would send it: get <host/path> [curl options]
get() {
    local url="$1"; shift
    [[ "$url" == */* ]] || url+="/"
    curl -s -m 10 --connect-to "::$SUBNET.254:8000" --noproxy '*' -H "Accept: ${ACCEPT:-text/html}" -H 'X-Forwarded-For: 198.51.100.7' \
        -H 'X-Forwarded-Proto: https' "$@" "http://$url"
}
code() { get "$@" -o /dev/null -w '%{http_code}'; }

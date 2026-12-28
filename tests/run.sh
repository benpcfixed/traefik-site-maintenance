#!/bin/bash
# Integration tests: every command, against a real Traefik. Needs root, Docker,
# curl, openssl and python3. Usage: sudo tests/run.sh [--coverage]
# shellcheck disable=SC2016
# shellcheck source=tests/bench.sh
. "$(dirname "${BASH_SOURCE[0]}")/bench.sh"
NGINX_IMAGE="$(sed -n 's/^TM_NGINX_IMAGE="\(.*\)"/\1/p' "$SRC/maintenance.conf.example")"
FAIL=0; COUNT=0
trap 'bench_down; rm -rf /tmp/tm-tools' EXIT

ok() { # $1=description, then a command
    local what="$1" out; shift
    COUNT=$((COUNT + 1))
    if out="$("$@" 2>&1)"; then echo "ok    $what"; else echo "FAIL  $what"; printf '%s\n' "$out" | head -8; FAIL=$((FAIL + 1)); fi
}
no()  { ! "$@"; }
is()  { [[ "$1" == "$2" ]] || { echo "got: $1 - expected: $2"; return 1; }; }
has() { [[ "$1" == *"$2"* ]] || { echo "'$2' not found in: ${1:0:600}"; return 1; }; }
m()   { "$T/maintenance.sh" "$@"; }
says() { local want="$1"; shift; has "$("$@" 2>&1)" "$want"; }       # output contains
matches() { local want="$1"; shift; "$@" 2>&1 | grep -E "$want" || { echo "no line matches: $want"; return 1; }; }
fails() { local want="$1" out; shift; out="$("$@" 2>&1)" && { echo "succeeded: $out"; return 1; }; has "$out" "$want"; }
until_code() { local i; for i in {1..40}; do [[ "$(code "$1")" == "$2" ]] && return 0; sleep .25; done; echo "never $2: ${i} tries"; return 1; }

# --- tools: clock that can be moved forward, coverage ------------------------
rm -rf /tmp/tm-tools; mkdir -p /tmp/tm-tools; echo 0 > /tmp/tm-tools/offset
cat > /tmp/tm-tools/date << 'EOF'
#!/bin/sh
[ "$*" = "+%s" ] && exec expr "$(/usr/bin/date +%s)" + "$(cat /tmp/tm-tools/offset)"
exec /usr/bin/date "$@"
EOF
# Waits are five times shorter.
cat > /tmp/tm-tools/sleep << 'EOF'
#!/bin/sh
[ "$*" = "1" ] && exec /usr/bin/sleep .2
exec /usr/bin/sleep "$@"
EOF
chmod 755 /tmp/tm-tools/date /tmp/tm-tools/sleep
export PATH="/tmp/tm-tools:$PATH"
forward() { # moved into place: a running command never reads an empty file
    echo $(($(cat /tmp/tm-tools/offset) + $1)) > /tmp/tm-tools/offset.new
    mv /tmp/tm-tools/offset.new /tmp/tm-tools/offset
}
if [[ "${1:-}" == "--coverage" ]]; then
    # shellcheck disable=SC2016
    printf 'exec 19>>/tmp/tm-cov.log\nBASH_XTRACEFD=19\nPS4=%s\nset -x\n' "'+@\${BASH_SOURCE}:\${LINENO}@ '" > /tmp/tm-tools/trace
    rm -f /tmp/tm-cov.log
    export BASH_ENV=/tmp/tm-tools/trace
fi

echo "== installation"
bench_up || exit 1
ok "help"                         says "--relay-ip" "$SRC/install.sh" --help
ok "unknown option"               fails "Unknown option" "$SRC/install.sh" --nope
ok "missing value"                fails "Missing value" "$SRC/install.sh" --target
ok "unknown example"              fails "Unknown example" "$SRC/install.sh" --yes --lang en --example nope
ok "missing Traefik directory"    fails "not writable" "$SRC/install.sh" --yes --target /tmp/tm-tools/x --traefik-config-dir /nonexistent
ok "answers typed, then refused"  says "Annule" bash -c "printf 'fr\n/tmp/tm-tools/x\n$B/dynamic\n\n\n\nn\n' | $SRC/install.sh"
ok "installation"                 bench_install
ok "update keeps the settings"    says "maintenance.conf kept" "$SRC/install.sh" --yes --lang en --target "$T"
ok "settings still there"         grep -q 'TM_ORG_NAME="Org & Co"' "$T/maintenance.conf"

echo "== configuration"
ok "not generated yet"            fails "reload" m warning-on admin
ok "check"                        says "0 error(s)" m check
ok "reload"                       m reload
ok "applied by Traefik"           until_code shop.example.test 200     # up to 2 s after the reload
ok "test: every site answers"     m test
no_pipe_error() { local out; out="$(trap '' PIPE; m test 2>&1)" && has "$out" shopapi && no grep 'Broken pipe' <<< "$out"; }
ok "test: without SIGPIPE"        no_pipe_error
ok "containers without privilege" is "$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.CapDrop}} {{.Config.User}} {{len .HostConfig.PortBindings}}' maintenance-relay maintenance-page | sort -u)" "true [ALL] 101:101 0"
bad_conf() { # $1=setting $2=value $3=expected message
    cp "$T/maintenance.conf" /tmp/tm-tools/conf
    setting "$1" "$2"
    fails "$3" m check; local rc=$?
    cp /tmp/tm-tools/conf "$T/maintenance.conf"
    return $rc
}
ok "bad address"                  bad_conf TM_RELAY_IP "1.2.3" "TM_RELAY_IP"
ok "bad time zone"                bad_conf TM_TIMEZONE "Mars/Base" "TM_TIMEZONE"
ok "bad logo"                     bad_conf TM_LOGO_FILE "/etc/passwd" "TM_LOGO_FILE"
ok "injection in a CSS color"     bad_conf TM_COLOR_ACCENT "red;}" "TM_COLOR_ACCENT"
ok "relay not trusted"            bad_conf TM_RELAY_IP "172.31.99.25" "trustedIPs"
ok "static file missing"          bad_conf TM_TRAEFIK_STATIC_FILE /nope "Cannot read"
ok "auto page still referenced"   bad_conf TM_AUTO_PAGE no "every site would be down"
ok "unknown network"              bad_conf TM_DOCKER_NETWORK nope "network not found"
ok "unknown group"                bad_conf TM_FILE_GROUP nope "Unknown group"
ok "missing Traefik directory"    bad_conf TM_TRAEFIK_CONFIG_DIR /nope "not writable"
grep -v 'notAppend\|maintenance-auto' "$B/traefik.yml" > /tmp/tm-tools/static.yml
cp "$T/maintenance.conf" /tmp/tm-tools/conf
setting TM_TRAEFIK_STATIC_FILE /tmp/tm-tools/static.yml
ok "relay address appended: reminder" says "do NOT set it" m check
setting TM_TRAEFIK_STATIC_FILE ""; ok "static file not given: reminder" says "check by hand" m check
setting TM_NGINX_IMAGE "nginx:alpine"; ok "Docker stopped" fails "Docker does not answer" env DOCKER_HOST=unix:///nope "$T/maintenance.sh" check
ok "colors in a terminal" says $'\033[0;32mOK' script -qec "$T/maintenance.sh check" /dev/null
ok "image not pinned: reminder" says "not pinned" m check
cp /tmp/tm-tools/conf "$T/maintenance.conf"
{ echo 'TM_EVIL="1"'; echo 'touch /tmp/tm-tools/executed'; echo 'TM_LANG="$(touch /tmp/tm-tools/executed)"'; } >> "$T/maintenance.conf"
ok "settings are not executed"    says "ignored line" m version
ok "nothing was executed"         no test -e /tmp/tm-tools/executed
cp /tmp/tm-tools/conf "$T/maintenance.conf"
setting TM_LANG xx; ok "unknown language: English" says "using English" m version
cp /tmp/tm-tools/conf "$T/maintenance.conf"
cp "$T/apps.conf" /tmp/tm-tools/apps; cp "$T/envs.conf" /tmp/tm-tools/envs
# shellcheck disable=SC2016
printf 'Bad|x`y|z|opt=1\nadmin|a.b|A|\nempty||E|\n' >> "$T/apps.conf"
ok "bad name"                     fails "Invalid name 'Bad'" m check
ok "bad target"                   fails "invalid target 'x\`y'" m check
ok "bad option"                   fails "invalid option 'opt=1'" m check
ok "duplicate"                    fails "'admin' defined twice" m check
ok "bad configuration: no reload" fails "nothing was changed" m reload
: > "$T/apps.conf"; ok "no application" fails "No application" m check
ok "no application: no switch"    fails "No application" m maintenance-on
rm "$T/apps.conf"; ok "no apps.conf" fails "No application" m check
cp /tmp/tm-tools/apps "$T/apps.conf"
echo 'BAD|x||' > "$T/envs.conf"; ok "bad environment" fails "invalid line 'BAD'" m check
rm "$T/envs.conf"; ok "no environment" fails "No environment" m status
cp /tmp/tm-tools/envs "$T/envs.conf"

echo "== warning"
ok "warning on a group"           says "shopapi: warning displayed" m warning-on shop 10 --return 23:59 --message 'Hi <b>{{env "HOME"}}@@TITLE@@'
page="$(get shop.example.test)"
ok "banner in the page"           has "$page" 'id="tm-banner"'
ok "popup in the page"            has "$page" 'id="tm-popup"'
ok "message escaped"              has "$page" 'Hi &lt;b&gt;{{env &quot;HOME&quot;}}'
ok "description escaped"          has "$page" 'Shop &lt;1&gt;, Shop API'
ok "return time"                  has "$page" 'Expected return: <strong>23:59'
ok "no script injected"           no has "$page" '<script'
ok "visitor's address kept"       has "$page" '"ip":"198.51.100.7","proto":"https"'
ok "Traefik middlewares applied"  has "$page" '"auth":"done-by-traefik"'
ok "internal key not disclosed"   no has "$page" '"key"'
ok "other sites untouched"        no has "$(get admin.example.test)" 'tm-banner'
hdr="$(get shop.example.test -o /dev/null -D - | tr -d '\r')"
ok "CSP of the site unchanged"    has "$hdr" "Content-Security-Policy: default-src 'none'; style-src 'self'"
ok "pages not stored"             has "$hdr" "Cache-Control: no-store"
ok "cookie protected"             has "$hdr" "HttpOnly; SameSite=Lax; Secure"
end="$(sed -n 's/.*tm_seen_shop_prod=\([0-9]*\);.*/\1/p' <<< "$hdr")"
ok "popup only once"              no has "$(get shop.example.test -b "tm_seen_shop_prod=$end")" 'tm-popup'
ok "banner every time"            has "$(get shop.example.test -b "tm_seen_shop_prod=$end")" 'tm-banner'
ok "popup again for a new warning" has "$(get shop.example.test -b "tm_seen_shop_prod=1")" 'tm-popup'
ok "nothing in an iframe"         no has "$(get shop.example.test -H 'Sec-Fetch-Dest: iframe')" 'tm-banner'
ok "cookie not Secure over HTTP"  no has "$(get shop.example.test -o /dev/null -D - -H 'X-Forwarded-Proto: http')" 'Secure'
api="$(get shop.example.test/api -i)"
ok "API answer untouched"         has "$api" 'Cache-Control: max-age=60'
ok "no cookie on an API"          no has "$api" 'Set-Cookie'
head -c 5000000 /dev/zero | tr '\0' a > /tmp/tm-tools/big
ok "5 MB upload"                  has "$(get shop.example.test/api --data-binary @/tmp/tm-tools/big)" '"method":"POST"'
ok "path kept as is"              has "$(get 'shop.example.test/api?a=1&b=%2F%20c')" '"uri":"/api?a=1&b=%2F%20c"'
css="$(get "shop.example.test/.tm/w/countdown.css?f=$end")"
ok "countdown (MM:SS)"            has "$css" 'animation:tm-left'
ok "countdown over one hour"      has "$(get "shop.example.test/.tm/w/countdown.css?f=$(($(date +%s) + 7200))")" 'counter(h,'
ok "countdown finished"           no has "$(get "shop.example.test/.tm/w/countdown.css?f=1000000000")" 'animation'
ok "countdown: bad parameter"     is "$(code 'shop.example.test/.tm/w/countdown.css?f=1%7D')" 404
ok "relay closed to other containers" is "$(docker exec tm-app curl -s -o /dev/null -w '%{http_code}' http://maintenance-relay:8080/)" 403
ok "unknown key: no banner"       no has "$(docker exec tm-traefik wget -qO- --header 'X-Tm-App: ../../etc/passwd' --header 'Host: admin.example.test' http://maintenance-relay:8080/)" 'root:'
ok "countdown not restarted"      says "countdown kept" m warning-on shop 30
ok "status"                       says "WARNING (until" m status
ok "reload keeps the warning"     m reload
ok "same end after reload"        has "$(get shop.example.test)" "f=$end"
ok "bad time"                     fails "Invalid time" m warning-on admin 25:00
ok "unknown application"          fails "Unknown application" m warning-on nope
ok "warning-off"                  says "warning lifted" m warning-off shop
ok "path: warning on /App"        m warning-on pfx 5
ok "path: banner on /App/x"       has "$(get apps.example.test/App/x)" 'tm-banner'
ok "path: /Application untouched" no has "$(get apps.example.test/Application)" 'tm-banner'
ok "warning-off, all"             m warning-off

echo "== maintenance"
ok "maintenance with bypass"      m maintenance-on admin --return 90 --message 'Back <soon>'
ok "503 for a page"               is "$(code admin.example.test/any/path)" 503
page="$(get admin.example.test -i)"
ok "page: message"                has "$page" 'Back &lt;soon&gt;'
ok "page: organisation"           has "$page" 'Org &amp; Co'
ok "page: Retry-After"            has "$page" 'Retry-After: 5'
ok "page: strict CSP"             has "$page" "Content-Security-Policy: default-src 'none'"
ok "page: nothing left to fill"   no has "$page" '@@'
ok "503 for a POST"               is "$(code admin.example.test/api -d x=1)" 503
ok "503 for a 5 MB POST"          is "$(code admin.example.test/api --data-binary @/tmp/tm-tools/big)" 503
ok "JSON for an API"              has "$(ACCEPT=application/json get admin.example.test/api)" '{"error":"maintenance"}'
ok "style sheet"                  is "$(code admin.example.test/.tm/p/page.css)" 200
ok "no other file served"         is "$(code admin.example.test/.tm/p/../conf/nginx.conf --path-as-is)" 503
ok "bypass address"               is "$(code admin.example.test -H 'Cf-Connecting-Ip: 203.0.113.5')" 200
ok "other address"                is "$(code admin.example.test -H 'Cf-Connecting-Ip: 203.0.113.6')" 503
ok "other sites open"             is "$(code shop.example.test)" 200
ok "status with return"           says "MAINTENANCE (expected return" m status
ok "no warning over a maintenance" says "already in maintenance" m warning-on admin
docker restart -t 1 tm-traefik >/dev/null
ok "survives a Traefik restart"   until_code admin.example.test 503
ok "maintenance-off"              says "site reopened" m maintenance-off admin
ok "reopened"                     is "$(code admin.example.test)" 200
ok "--ip"                         m maintenance-on admin --ip 203.0.113.9
ok "--ip replaces the default"    is "$(code admin.example.test -H 'Cf-Connecting-Ip: 203.0.113.5')$(code admin.example.test -H 'Cf-Connecting-Ip: 203.0.113.9')" 503200
ok "reload keeps the bypass"      m generate
ok "bypass still there"           is "$(sleep 3; code admin.example.test -H 'Cf-Connecting-Ip: 203.0.113.9')" 200
cp "$T/maintenance.conf" /tmp/tm-tools/conf
setting TM_TRAEFIK_CONFIG_DIR /proc; ok "directory not writable" fails "Cannot write" m maintenance-on admin
cp /tmp/tm-tools/conf "$T/maintenance.conf"
ok "bad --ip"                     fails "Invalid address" m maintenance-on admin --ip 'x`'
ok "--ip without value"           fails "Missing value" m maintenance-on admin --ip
ok "all-off"                      says "back to normal" m all-off

echo "== grace period"
m maintenance-on shop > /tmp/tm-tools/grace 2>&1 & pid=$!
ok "front closed at once"         until_code shop.example.test 503
ok "API still open"               is "$(code shopapi.example.test)" 200
ok "status: pending"              matches 'shopapi: grace period until .*[0-9]{2}:[0-9]{2}' m status
forward 301; wait $pid; rc=$?
ok "end of the command"           is $rc 0
ok "API closed"                   is "$(code shopapi.example.test)" 503
m all-off >/dev/null
m maintenance-on shop > /tmp/tm-tools/grace 2>&1 & pid=$!
until_code shop.example.test 503; m all-off >/dev/null; forward 301; wait $pid
ok "all-off cancels the grace"    has "$(cat /tmp/tm-tools/grace)" "changed in the meantime"
ok "API not closed afterwards"    is "$(code shopapi.example.test)" 200

echo "== auto"
m auto admin 10 --message Auto > /tmp/tm-tools/auto 2>&1 & pid=$!
until grep -q '^# tm-mode' "$B/dynamic/maintenance-warning-admin-prod.yml" 2>/dev/null; do sleep .2; done; sleep 3
ok "warning first"                has "$(get admin.example.test)" 'tm-banner'
forward 601; wait $pid; rc=$?
ok "end of the command"           is $rc 0
ok "then maintenance"             is "$(code admin.example.test)" 503
ok "message kept"                 has "$(get admin.example.test)" '>Auto<'
ok "title with its time"          matches ': warning, then maintenance at .*[0-9]{2}:[0-9]{2}' cat /tmp/tm-tools/auto
ok "no printf error"              no grep 'invalid format' /tmp/tm-tools/auto /tmp/tm-tools/grace
m all-off >/dev/null
ok "auto-bg"                      says "Started in the background" m auto-bg admin 5 --return 30 --message Bg --ip 203.0.113.9
sleep 4
ok "auto-bg: warning"             has "$(get admin.example.test)" 'tm-banner'
m all-off >/dev/null; forward 301; sleep 3
ok "all-off cancels auto-bg"      says "changed in the meantime" m logs auto
ok "site still open"              is "$(code admin.example.test)" 200

echo "== emergency"
m warning-on shop 5 >/dev/null
ok "one application"              m emergency-on admin
ok "no bypass"                    is "$(code admin.example.test -H 'Cf-Connecting-Ip: 203.0.113.5')" 503
ok "status"                       says "EMERGENCY" m status
ok "everything"                   says "shopapi: closed, checked" m urgence-on --message "Back soon"
ok "undeclared site closed too"   is "$(code undeclared.example.test)" 503
ok "site in warning closed too"   is "$(code shop.example.test -H 'X-Tm-Relay: 1')" 503
ok "path outside /App closed"     is "$(code apps.example.test/Application)" 503
ok "message"                      has "$(get undeclared.example.test)" "Back soon"
ok "style sheet served"           is "$(code undeclared.example.test/.tm/p/page.css)" 200
ok "reload keeps the emergency"   m reload
ok "still closed"                 is "$(code undeclared.example.test)" 503
ok "all-off does not reopen"      says "Emergency still active" m all-off
ok "still closed after all-off"   is "$(code shop.example.test)" 503
docker stop -t 1 maintenance-page >/dev/null
ok "page container stopped: closed" is "$(code undeclared.example.test)" 502
docker start maintenance-page >/dev/null; m maintenance-on admin >/dev/null
ok "emergency-off"                m emergency-off
ok "reopened when the command ends" is "$(code undeclared.example.test)" 200
ok "planned maintenance kept"     is "$(code admin.example.test)" 503
m all-off >/dev/null
m warning-on shop 5 >/dev/null; m emergency-on admin >/dev/null; docker stop -t 1 maintenance-page >/dev/null
ok "emergency-off without container" m emergency-off
ok "warning still displayed"      has "$(get shop.example.test)" 'tm-banner'
m all-off >/dev/null; docker stop -t 1 maintenance-page >/dev/null
ok "emergency without container"  m emergency-on
ok "container restarted, page back" is "$(code shop.example.test)" 503
cp "$T/maintenance.conf" /tmp/tm-tools/conf; setting TM_NGINX_RESOLVER 1:2:3:4:5
ok "relay that does not start"    fails "does not answer" m reload
cp /tmp/tm-tools/conf "$T/maintenance.conf"
mv "$T/.env" /tmp/tm-tools/env; docker stop -t 1 maintenance-page >/dev/null
ok "emergency not confirmed"      fails "not confirmed" m emergency-on admin
mv /tmp/tm-tools/env "$T/.env"
m emergency-off >/dev/null

echo "== automatic page"
m reload >/dev/null
auto="$(get broken.example.test -i)"
ok "original status kept"         has "$auto" "502 Bad Gateway"
ok "page displayed"               has "$auto" "temporarily unavailable"
printf 'dead|broken.{domain}|Dead|\n' >> "$T/apps.conf"; m generate >/dev/null
ok "dead site: maintenance"       m maintenance-on dead
ok "dead site: reopened"          m maintenance-off dead
sed -i '/^dead|/d' "$T/apps.conf"; m reload >/dev/null
ok "its style sheet"              is "$(code broken.example.test/.tm/p/page.css)" 200

echo "== HTTPS between the relay and Traefik"
cp "$T/maintenance.conf" /tmp/tm-tools/conf
setting TM_ENTRYPOINTS "web websecure"; setting TM_TLS yes; setting TM_RELAY_URL https://tm-traefik:8443
setting TM_RELAY_TLS_VERIFY no; setting TM_CERTRESOLVER ""
cat > "$T/apps.conf" << 'EOF'
secure|secure.{domain}|Secure|
EOF
tls() { curl -sk --noproxy '*' --connect-to "::$SUBNET.254:8443" -H 'Accept: text/html' "$@" https://secure.example.test/; }
ok "reload"                       m reload
ok "warning"                      m warning-on secure 5
ok "banner over HTTPS"            has "$(tls)" 'tm-banner'
setting TM_RELAY_TLS_VERIFY yes; m reload >/dev/null
ok "unknown certificate refused"  no has "$(tls)" '<h1>App'
ok "maintenance"                  m maintenance-on secure
ok "503 over HTTPS"               has "$(tls -i)" 'HTTP/2 503'
m all-off >/dev/null
setting TM_CERTRESOLVER le; ok "certificate resolver" m generate
m maintenance-on secure >/dev/null 2>&1
ok "resolver in the route"        grep -q 'certResolver: le' "$B/dynamic/maintenance-final-secure-prod.yml"
cp /tmp/tm-tools/apps "$T/apps.conf"; cp /tmp/tm-tools/conf "$T/maintenance.conf"
ok "application removed: cleaned" says "file deleted" m reload

echo "== other settings"
printf 'a|A|example.test|\nb|B|b.example.test|MY_VAR\n' > "$T/envs.conf"
printf 'admin|admin.{domain}|Admin|envs=a\nroot|{domain}|Root|varnish=yes\npath|/P,x.{domain}|Path|envs=b\n' > "$T/apps.conf"
setting TM_WWW_ALIAS yes; setting TM_LIST_ALL yes; setting TM_CLIENT_IP_HEADER ""; setting TM_LANG fr
cp "$SRC/web/banner.css" /tmp/tm-tools/logo.svg; setting TM_LOGO_FILE /tmp/tm-tools/logo.svg
ok "check"                        m check
ok "reload"                       m reload
ok "-e required"                  fails "Plusieurs environnements" m status
ok "-e unknown"                   fails "inconnu" m -e c status
ok "application of another env"   fails "inconnue" m -e b warning-on admin
ok "maintenance, address of the connection" m -e a maintenance-on admin
ok "ClientIP in the route"        grep -q 'ClientIP(`203.0.113.5`)' "$B/dynamic/maintenance-final-admin-a.yml"
ok "logo in the page"             has "$(get admin.example.test)" 'src="/.tm/p/logo.svg"'
ok "French page"                  has "$(get admin.example.test)" 'Maintenance en cours'
ok "logo served"                  is "$(code admin.example.test/.tm/p/logo.svg)" 200
m -e a warning-on root 1500 >/dev/null 2>&1
ok "www alias"                    grep -q 'Host(`www.example.test`)' "$B/dynamic/maintenance-warning-root-a.yml"
ok "date shown when not today"    says "/" m -e a status
m -e b warning-on path 5 >/dev/null 2>&1
ok "domain resolved by Traefik"   grep -q 'Host(`{{env "MY_VAR"}}`) || Host(`www.{{env "MY_VAR"}}`)) && (Path(`/P`) || PathPrefix(`/P/`))' "$B/dynamic/maintenance-warning-path-b.yml"
m -e b all-off >/dev/null; m -e a all-off >/dev/null
printf 'a|A||MY_VAR\n' > "$T/envs.conf"
ok "test without a known domain"  says " -" m test
ok "switch without a known domain" m warning-on root 5
m all-off >/dev/null
printf 'a|A|example.test|\n' > "$T/envs.conf"
printf 'admin|admin.{domain}|Admin|varnish=yes\nghost|ghost.{domain}|Ghost|\n' > "$T/apps.conf"
ok "test: unknown route"          fails "404" m test
ok "varnish disabled"             fails "desactive" m varnish-restart
setting TM_VARNISH_ENABLED yes; setting TM_VARNISH_CONTAINER tm-varnish; setting TM_VARNISH_STABLE_SECONDS 1
m generate >/dev/null; m maintenance-on admin >/dev/null
ok "varnish missing: not reopened" fails "n'est PAS levee" m maintenance-off admin
ok "varnish-restart fails"        fails "pas redemarre" m varnish-restart
docker run -d --name tm-varnish --entrypoint true "$NGINX_IMAGE" >/dev/null
ok "varnish unstable"             fails "pas redemarre" m varnish-restart
docker rm -f tm-varnish >/dev/null
docker run -d --name tm-varnish --entrypoint sleep "$NGINX_IMAGE" 600 >/dev/null
( while :; do forward 1; sleep 1; done ) & ticker=$!
ok "varnish restarted first"      says "stable" m maintenance-off admin
kill $ticker
ok "varnish not concerned"        m maintenance-off ghost
cp /tmp/tm-tools/apps "$T/apps.conf"; cp /tmp/tm-tools/envs "$T/envs.conf"; cp /tmp/tm-tools/conf "$T/maintenance.conf"
ok "help"                         says "emergency-on" m --help
ok "version"                      says "$(cat "$SRC/VERSION")" m -V
ok "unknown command"              fails "Unknown command" m nope
for x in relay page; do ok "logs $x" m logs $x; done
ok "logs: usage"                  fails "Usage" m logs
m reload >/dev/null

echo "== detect"
ok "from the files"               says "admin|admin.{domain}|admin|" m detect
ok "path"                         grep -q '^app|apps.{domain}/App|App|' "$T/apps.conf.detected"
ok "group and grace"              grep -q '^shopapi|shopapi.{domain}|shopapi|group=shop;grace=yes' "$T/apps.conf.detected"
ok "from the API"                 says "shop|shop.{domain}|shop|group=shop" m detect --api "http://$SUBNET.254:8080"
ok "API not answering"            fails "Detection failed" m detect --api "http://$SUBNET.254:9"
ok "unit tests"                   python3 -m unittest -q "$HERE/test_detect.py"

echo "== admin group"
ok "installation with a group"    "$SRC/install.sh" --yes --lang en --target "$B/grp" --traefik-config-dir "$B/dynamic" --network $NET --relay-ip $SUBNET.253 --group tm-test-grp --user nobody
ok "shared directory"             is "$(stat -c '%a %G' "$B/dynamic")" "2775 tm-test-grp"
ok "scripts not writable"         is "$(stat -c '%a' "$B/grp/maintenance.sh")" 755
sed -i "s|^TM_LOG_DIR=.*|TM_LOG_DIR=\"$B/log2\"|; s|^TM_TRAEFIK_STATIC_FILE=.*|TM_TRAEFIK_STATIC_FILE=\"$B/traefik.yml\"|; s|^TM_AUTO_PAGE=.*|TM_AUTO_PAGE=\"yes\"|" "$B/grp/maintenance.conf"
ok "generated files shared"       "$B/grp/maintenance.sh" generate
ok "mode of the files"            is "$(stat -c '%a %G' "$B/dynamic/maintenance-common.yml")" "664 tm-test-grp"

echo "== uninstallation"
ok "help"                         says "--purge" "$B/grp/uninstall.sh" --help
ok "unknown option"               fails "Unknown option" "$B/grp/uninstall.sh" --nope
ok "auto page still used: refused" fails "every site would be down" "$B/grp/uninstall.sh" --yes
sed -i 's|^TM_TRAEFIK_STATIC_FILE=.*|TM_TRAEFIK_STATIC_FILE=""|' "$B/grp/maintenance.conf"
ok "static file unknown: refused" fails "TM_AUTO_PAGE is active" "$B/grp/uninstall.sh" --yes
ok "cancelled"                    says "Cancelled" bash -c "echo n | $B/grp/uninstall.sh --force"
touch "$B/grp/mine"
ok "with --purge"                 "$B/grp/uninstall.sh" --yes --force --purge
ok "directory mode restored"      is "$(stat -c '%a %G' "$B/dynamic")" "755 root"
ok "group deleted"                no getent group tm-test-grp
ok "other files kept"             is "$(ls "$B/grp")" mine
sed -i 's/, maintenance-auto@file//' "$B/traefik.yml"; docker restart -t 1 tm-traefik >/dev/null
m reload >/dev/null; m maintenance-on admin >/dev/null
ok "with a maintenance running"   "$T/uninstall.sh" --yes
ok "site reopened"                until_code admin.example.test 200
ok "no file left in Traefik"      is "$(ls "$B/dynamic")" sites.yml
ok "no container left"            is "$(docker ps -aq --filter name=maintenance-)" ""
ok "settings kept"                test -f "$T/maintenance.conf"

echo ""
echo "$((COUNT - FAIL)) / $COUNT"
unset BASH_ENV
if [[ "${1:-}" == "--coverage" ]]; then python3 "$HERE/coverage.py" /tmp/tm-cov.log "$SRC" || FAIL=1; fi
[[ $FAIL -eq 0 ]]

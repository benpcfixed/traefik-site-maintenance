#!/bin/bash
# Real browsers in front of the bench. Usage: sudo tests/browsers.sh [screenshot directory]
# shellcheck source=tests/bench.sh
. "$(dirname "${BASH_SOURCE[0]}")/bench.sh"
NGINX_IMAGE="$(sed -n 's/^TM_NGINX_IMAGE="\(.*\)"/\1/p' "$SRC/maintenance.conf.example")"
PW=1.66.1
SHOTS="${1:-/tmp/tm-shots}"
trap bench_down EXIT
mkdir -p "$SHOTS" /tmp/tm-pw && chmod 777 "$SHOTS"
[[ -d /tmp/tm-pw/node_modules/playwright ]] || npm install --silent --no-audit --no-fund --ignore-scripts --prefix /tmp/tm-pw "playwright@$PW" || exit 1
bench_up && bench_install || exit 1
[[ -z "${TM_TEST_LANG:-}" ]] || setting TM_LANG "$TM_TEST_LANG"
cd "$T" || exit 1
./maintenance.sh reload >/dev/null 2>&1 || exit 1
./maintenance.sh warning-on shop 12 --return 23:45 || exit 1
./maintenance.sh maintenance-on admin --return 23:45 --message "Update to version 2" || exit 1
END="$(sed -n 's/^# tm-end: //p' "$B/dynamic/maintenance-warning-shop-prod.yml")"
docker run --rm --network $NET --add-host "shop.example.test:$SUBNET.254" --add-host "admin.example.test:$SUBNET.254" \
    -e END="$END" -e SHOTS=/shots -v "$SHOTS:/shots" -v /tmp/tm-pw/node_modules:/w/node_modules:ro \
    -v "$HERE/browsers.js:/w/browsers.js:ro" -w /w "mcr.microsoft.com/playwright:v$PW-noble" node browsers.js

#!/bin/bash
# =============================================================================
# traefik-site-maintenance - uninstaller. Reopens the sites, then removes the Traefik
# files, the containers and the generated files.
# =============================================================================
set -o pipefail

TM_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$TM_ROOT/lib/common.sh"
tm_init

PURGE=0; YES=0; FORCE=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --purge)   PURGE=1 ;;
        --yes|-y)  YES=1 ;;
        --force)   FORCE=1 ;;
        -h|--help) tm_uninstall_help; exit 0 ;;
        *) die "$(t err_unknown_option "$1")" ;;
    esac
    shift
done

GROUP=""; GROUP_CREATED="no"; CONFIG_DIR=""; CONFIG_DIR_MODE=""; CONFIG_DIR_GROUP=""
[[ -f "$TM_MANIFEST" ]] && parse_settings "$TM_MANIFEST" '^(GROUP|GROUP_CREATED|CONFIG_DIR|CONFIG_DIR_MODE|CONFIG_DIR_GROUP)$'

title "traefik-site-maintenance $TM_VERSION - $(t unin_title)"

# An entry point that refers to a missing middleware takes every site down.
if [[ $FORCE -eq 0 && "$TM_AUTO_PAGE" == "yes" ]]; then
    [[ -r "$TM_TRAEFIK_STATIC_FILE" ]] || die "$(t unin_auto_unknown)"
    if grep -vE '^[[:space:]]*#' "$TM_TRAEFIK_STATIC_FILE" | grep -q 'maintenance-auto@file'; then
        die "$(t unin_auto "$TM_TRAEFIK_STATIC_FILE")"
    fi
fi
if [[ $YES -eq 0 ]]; then
    confirm "$(t unin_confirm)" || { t cancelled; echo ""; exit 0; }
fi

step() { # $1=description, then the command
    local what="$1"; shift
    if "$@" >/dev/null 2>&1; then log_ok "$(t unin_removed "$what")"; else die "$(t unin_failed "$what")"; fi
}

# The routes first, then (Traefik applies within 2 s) what they lead to.
step "maintenance-{warning,final,emergency}" rm -f "$TM_TRAEFIK_CONFIG_DIR"/maintenance-{warning,final}-*.yml \
    "$TM_TRAEFIK_CONFIG_DIR/maintenance-emergency.yml"
sleep 3
step "maintenance-common.yml" rm -f "$TM_TRAEFIK_CONFIG_DIR/maintenance-common.yml"
if [[ -f "$TM_ROOT/.env" ]]; then
    step "$TM_RELAY_CONTAINER, $TM_PAGE_CONTAINER" docker compose --project-directory "$TM_ROOT" down
fi
step "run/, .env" rm -rf "$TM_ROOT/run" "$TM_ROOT/.env" "$TM_ROOT/apps.conf.detected"

if [[ -n "$GROUP" ]]; then
    chgrp "$CONFIG_DIR_GROUP" "$CONFIG_DIR" || die "$(t unin_failed "$CONFIG_DIR")"
    chmod "00$CONFIG_DIR_MODE" "$CONFIG_DIR" || die "$(t unin_failed "$CONFIG_DIR")"
fi
if [[ $PURGE -eq 1 ]]; then
    [[ "$GROUP_CREATED" == "yes" ]] && step "$GROUP" groupdel "$GROUP"
    rm -f "$TM_LOG_DIR"/auto-*.log
    rmdir "$TM_LOG_DIR" 2>/dev/null
    # Only the files of the package: anything else in the directory is kept.
    for item in maintenance.sh install.sh docker-compose.yml lang web templates examples maintenance.conf.example \
        LICENSE README.md README.fr.md CHANGELOG.md maintenance.conf envs.conf apps.conf .install-manifest; do
        rm -rf "${TM_ROOT:?}/$item"
    done
fi
log_ok "$(t unin_done "$TM_RELAY_IP")"
if [[ $PURGE -eq 1 ]]; then
    rm -rf "${TM_ROOT:?}/lib" "$TM_ROOT/VERSION" "$TM_ROOT/uninstall.sh"
    cd / && rmdir "$TM_ROOT" 2>/dev/null
fi
exit 0

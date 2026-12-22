#!/bin/bash
# =============================================================================
# traefik-site-maintenance - installer. Copies the package, creates the three
# configuration files, optionally sets up a shared admin group. Existing
# configuration files are kept: also used to update an installation.
# =============================================================================
set -o pipefail
umask 022

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TM_ROOT="$SRC_DIR"
# shellcheck source=lib/common.sh
. "$SRC_DIR/lib/common.sh"

OPT_LANG=""; OPT_TARGET=""; OPT_CONFIG_DIR=""; OPT_NETWORK=""; OPT_RELAY_IP=""; OPT_RELAY_URL=""
OPT_EXAMPLE="single-env"; OPT_GROUP=""; OPT_YES=0; HELP=0
OPT_USERS=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --yes|-y)  OPT_YES=1; shift; continue ;;
        -h|--help) HELP=1; shift; continue ;;
        --lang|--target|--traefik-config-dir|--network|--relay-ip|--relay-url|--example|--group|--user) ;;
        *) die "Unknown option: $1" ;;
    esac
    [[ $# -ge 2 ]] || die "Missing value after $1"
    case "$1" in
        --lang)               OPT_LANG="$2" ;;
        --target)             OPT_TARGET="$2" ;;
        --traefik-config-dir) OPT_CONFIG_DIR="$2" ;;
        --network)            OPT_NETWORK="$2" ;;
        --relay-ip)           OPT_RELAY_IP="$2" ;;
        --relay-url)          OPT_RELAY_URL="$2" ;;
        --example)            OPT_EXAMPLE="$2" ;;
        --group)              OPT_GROUP="$2" ;;
        --user)               OPT_USERS+=("$2") ;;
    esac
    shift 2
done

ask() { # $1=variable $2=question $3=default
    local answer=""
    [[ -n "${!1}" ]] && return 0
    if [[ $OPT_YES -eq 0 ]]; then read -r -p "$2 [$3]: " answer; fi
    printf -v "$1" '%s' "${answer:-$3}"
}

[[ $HELP -eq 1 ]] && OPT_LANG="${OPT_LANG:-en}"
ask OPT_LANG "Language / Langue (en, fr)" en
tm_load_lang "$OPT_LANG"
[[ $HELP -eq 1 ]] && { tm_install_help; exit 0; }

title "traefik-site-maintenance $TM_VERSION - $(t inst_title)"
docker compose version >/dev/null 2>&1 || die "$(t inst_need_docker)"
[[ -z "$OPT_GROUP" || $EUID -eq 0 ]] || die "$(t inst_need_root)"
[[ "$OPT_EXAMPLE" =~ ^(single-env|multi-env|path-prefix)$ ]] || die "$(t inst_bad_example "$OPT_EXAMPLE")"

ask OPT_TARGET "$(t inst_ask_target)" /opt/traefik-site-maintenance
conf="$OPT_TARGET/maintenance.conf"
if [[ ! -f "$conf" ]]; then
    ask OPT_CONFIG_DIR "$(t inst_ask_config_dir)" /opt/traefik/config
    ask OPT_NETWORK    "$(t inst_ask_network)"    proxy
    ask OPT_RELAY_IP   "$(t inst_ask_relay_ip)"   ""
    ask OPT_RELAY_URL  "$(t inst_ask_relay_url)"  https://traefik:443
    [[ -d "$OPT_CONFIG_DIR" ]] || die "$(t err_config_dir "$OPT_CONFIG_DIR")"
fi
if [[ $OPT_YES -eq 0 ]]; then
    confirm "$(t inst_confirm "$OPT_TARGET")" || { t cancelled; echo ""; exit 0; }
fi

mkdir -p "$OPT_TARGET" || die "$(t err_write "$OPT_TARGET")"
OPT_TARGET="$(cd "$OPT_TARGET" && pwd)"
conf="$OPT_TARGET/maintenance.conf"
if [[ "$OPT_TARGET" != "$SRC_DIR" ]]; then
    for item in maintenance.sh install.sh uninstall.sh docker-compose.yml lib lang web templates examples \
        maintenance.conf.example LICENSE README.md README.fr.md CHANGELOG.md VERSION; do
        rm -rf "${OPT_TARGET:?}/$item"
        cp -r "$SRC_DIR/$item" "$OPT_TARGET/" || die "$(t err_write "$OPT_TARGET/$item")"
    done
fi
chmod 755 "$OPT_TARGET"/{maintenance,install,uninstall}.sh

set_conf() { # $1=key $2=value ; quotes and line breaks cannot be stored
    local line out="" value="${2//[\"$'\n']/}"
    while IFS= read -r line; do
        [[ "$line" == "$1="* ]] && line="$1=\"$value\""
        out+="$line"$'\n'
    done < "$conf"
    printf '%s' "$out" > "$conf"
}

if [[ -f "$conf" ]]; then
    log_info "$(t inst_kept maintenance.conf)"
else
    cp "$OPT_TARGET/maintenance.conf.example" "$conf" || die "$(t err_write "$conf")"
    set_conf TM_LANG "$OPT_LANG"
    set_conf TM_TIMEZONE "$(cat /etc/timezone 2>/dev/null || echo UTC)"
    set_conf TM_TRAEFIK_CONFIG_DIR "$OPT_CONFIG_DIR"
    set_conf TM_DOCKER_NETWORK "$OPT_NETWORK"
    set_conf TM_RELAY_IP "$OPT_RELAY_IP"
    set_conf TM_RELAY_URL "$OPT_RELAY_URL"
    set_conf TM_FILE_GROUP "$OPT_GROUP"
    log_ok "$(t inst_created maintenance.conf)"
fi
for f in envs.conf apps.conf; do
    if [[ -f "$OPT_TARGET/$f" ]]; then
        log_info "$(t inst_kept "$f")"
    else
        cp "$OPT_TARGET/examples/$OPT_EXAMPLE/$f" "$OPT_TARGET/$f" || die "$(t err_write "$f")"
        log_ok "$(t inst_created "$f")"
    fi
done

# --- shared admin group ------------------------------------------------------
# Members can write the configuration and the generated files, not the scripts:
# these may be run by root.
if [[ -n "$OPT_GROUP" && ! -f "$OPT_TARGET/.install-manifest" ]]; then
    TM_CONF="$conf"; tm_load_conf
    created="no"
    if ! getent group "$OPT_GROUP" >/dev/null; then
        groupadd "$OPT_GROUP" || exit 1
        created="yes"
    fi
    for u in "${OPT_USERS[@]}"; do usermod -aG "$OPT_GROUP" "$u" || exit 1; done
    printf 'GROUP="%s"\nGROUP_CREATED="%s"\nCONFIG_DIR="%s"\nCONFIG_DIR_MODE="%s"\nCONFIG_DIR_GROUP="%s"\n' \
        "$OPT_GROUP" "$created" "$TM_TRAEFIK_CONFIG_DIR" \
        "$(stat -c %a "$TM_TRAEFIK_CONFIG_DIR")" "$(stat -c %G "$TM_TRAEFIK_CONFIG_DIR")" \
        > "$OPT_TARGET/.install-manifest"
    mkdir -p "$OPT_TARGET/run" "$TM_LOG_DIR"
    chgrp "$OPT_GROUP" "$TM_TRAEFIK_CONFIG_DIR" "$OPT_TARGET/run" "$TM_LOG_DIR"
    chmod 2775 "$TM_TRAEFIK_CONFIG_DIR" "$OPT_TARGET/run" "$TM_LOG_DIR"
    chgrp "$OPT_GROUP" "$OPT_TARGET"/{maintenance,envs,apps}.conf
    chmod 664 "$OPT_TARGET"/{maintenance,envs,apps}.conf
fi

log_ok "$(t inst_done "$OPT_TARGET")"
tm_next_steps "$OPT_TARGET"

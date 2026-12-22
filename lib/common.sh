#!/bin/bash
# =============================================================================
# traefik-site-maintenance - shared library, sourced by the three scripts.
# The caller must set TM_ROOT (package directory) before sourcing.
# =============================================================================

TM_VERSION="$(cat "$TM_ROOT/VERSION")"

# Bash >= 5.2 expands "&" in pattern substitutions; the texts contain HTML
# entities, so this must be off. Older versions do not know the option.
shopt -u patsub_replacement 2>/dev/null || true

if [[ -t 1 ]]; then
    RED=$'\033[0;31m'; GREEN=$'\033[0;32m'; YELLOW=$'\033[1;33m'; BLUE=$'\033[0;34m'
    CYAN=$'\033[0;36m'; NC=$'\033[0m'
else
    RED=''; GREEN=''; YELLOW=''; BLUE=''; CYAN=''; NC=''
fi

log_info()  { printf '%s\n' "${BLUE}[INFO]${NC} $1"; }
log_ok()    { printf '%s\n' "${GREEN}[OK]${NC} $1"; }
log_warn()  { printf '%s\n' "${YELLOW}[WARN]${NC} $1"; }
log_error() { printf '%s\n' "${RED}[ERROR]${NC} $1" >&2; }
die()       { log_error "$1"; exit 1; }
title()     { printf '\n%s\n\n' "${CYAN}== $1 ==${NC}"; }

TM_CONF="$TM_ROOT/maintenance.conf"
TM_ENVS_CONF="$TM_ROOT/envs.conf"
TM_APPS_CONF="$TM_ROOT/apps.conf"
TM_MANIFEST="$TM_ROOT/.install-manifest"

# -----------------------------------------------------------------------------
# Settings. The files are PARSED, never sourced: they may be writable by an
# admin group while the scripts run as root.
# -----------------------------------------------------------------------------
declare -gA TM_DEFAULTS=(
    [TM_LANG]="en"
    [TM_TIMEZONE]="UTC"
    [TM_TRAEFIK_CONFIG_DIR]="/opt/traefik/config"
    [TM_TRAEFIK_STATIC_FILE]=""
    [TM_TRAEFIK_CONTAINER]="traefik"
    [TM_TRAEFIK_API_URL]="http://localhost:8080"
    [TM_TRAEFIK_IP]=""
    [TM_ENTRYPOINTS]="websecure"
    [TM_TLS]="yes"
    [TM_CERTRESOLVER]=""
    [TM_WWW_ALIAS]="no"
    [TM_ROUTER_PRIORITY]="100000"
    [TM_DOCKER_NETWORK]="proxy"
    [TM_NGINX_IMAGE]="nginx:1.30.9-alpine@sha256:83cc137be6094da4a311e2882a048eb15d463ff06250f4c05dd611d27468bdce"
    [TM_RELAY_CONTAINER]="maintenance-relay"
    [TM_PAGE_CONTAINER]="maintenance-page"
    [TM_RELAY_IP]=""
    [TM_RELAY_URL]="https://traefik:443"
    [TM_RELAY_TLS_VERIFY]="yes"
    [TM_NGINX_RESOLVER]="127.0.0.11"
    [TM_BYPASS_IPS]=""
    [TM_CLIENT_IP_HEADER]=""
    [TM_AUTO_PAGE]="no"
    [TM_WARNING_MINUTES]="5"
    [TM_GRACE_MINUTES]="5"
    [TM_LIST_ALL]="no"
    [TM_FILE_GROUP]=""
    [TM_LOG_DIR]="/var/log/traefik-site-maintenance"
    [TM_VARNISH_ENABLED]="no"
    [TM_VARNISH_CONTAINER]="varnish"
    [TM_VARNISH_STABLE_SECONDS]="15"
    [TM_ORG_NAME]=""
    [TM_SUPPORT_EMAIL]=""
    [TM_LOGO_FILE]=""
    [TM_COLOR_PRIMARY]="#0f1b2d"
    [TM_COLOR_ACCENT]="#14b8a6"
)

parse_settings() { # $1=file $2=regex of the accepted keys
    local line key val
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
        if [[ "$line" =~ ^([A-Z_]+)=\"([^\"]*)\"[[:space:]]*(#.*)?$ ]]; then
            key="${BASH_REMATCH[1]}"; val="${BASH_REMATCH[2]}"
            if [[ "$key" =~ $2 ]]; then
                printf -v "$key" '%s' "$val"
                continue
            fi
        fi
        log_warn "$1: ignored line: $line" >&2
    done < "$1"
}

tm_load_conf() {
    local key keys
    for key in "${!TM_DEFAULTS[@]}"; do printf -v "$key" '%s' "${TM_DEFAULTS[$key]}"; done
    keys="$(IFS='|'; echo "${!TM_DEFAULTS[*]}")"
    if [[ -f "$TM_CONF" ]]; then parse_settings "$TM_CONF" "^(${keys})$"; fi
}

# -----------------------------------------------------------------------------
# Language. English is always loaded first: a missing key falls back to it.
# -----------------------------------------------------------------------------
declare -gA MSG=()
declare -gA WEB=()

tm_load_lang() { # $1=language
    # shellcheck source=/dev/null
    . "$TM_ROOT/lang/en.sh"
    if [[ "$1" != "en" ]]; then
        if [[ "$1" =~ ^[a-z]{2}$ && -f "$TM_ROOT/lang/$1.sh" ]]; then
            # shellcheck source=/dev/null
            . "$TM_ROOT/lang/$1.sh"
        else
            log_warn "Language '$1' not found, using English" >&2
        fi
    fi
}

t() { # $1=key, then printf arguments
    local fmt="${MSG[$1]:-$1}"
    shift
    # shellcheck disable=SC2059
    printf -- "$fmt" "$@"
}

confirm() { # $1=question ; returns 0 on yes
    local answer
    read -r -p "$1 $(t yes_no) " answer || return 1
    [[ "$answer" =~ ^([yY]|yes|[oO]|oui)$ ]]
}

# -----------------------------------------------------------------------------
# Environments: envs.conf  ->  name|label|domain|traefik_env_var
# -----------------------------------------------------------------------------
declare -ga ENV_NAMES=()
declare -gA ENV_LABEL_OF=() ENV_DOMAIN_OF=() ENV_VAR_OF=()

tm_load_envs() {
    ENV_NAMES=(); ENV_LABEL_OF=(); ENV_DOMAIN_OF=(); ENV_VAR_OF=()
    [[ -f "$TM_ENVS_CONF" ]] || return 0
    local name label domain var
    while IFS='|' read -r name label domain var || [[ -n "$name" ]]; do
        name="${name//[[:space:]]/}"
        [[ -z "$name" || "$name" == \#* ]] && continue
        ENV_NAMES+=("$name")
        ENV_LABEL_OF[$name]="${label:-$name}"
        ENV_DOMAIN_OF[$name]="${domain//[[:space:]]/}"
        ENV_VAR_OF[$name]="${var//[[:space:]]/}"
    done < "$TM_ENVS_CONF"
}

env_exists() {
    local e
    for e in "${ENV_NAMES[@]}"; do [[ "$e" == "$1" ]] && return 0; done
    return 1
}

# -----------------------------------------------------------------------------
# Applications: apps.conf  ->  name|target(s)|description|options
# -----------------------------------------------------------------------------
load_apps() {
    [[ -f "$TM_APPS_CONF" ]] || return 0
    tr -d '\r' < "$TM_APPS_CONF" | grep -v '^[[:space:]]*#' | grep '|' || true
}

opt_get() { # $1=options $2=key ; prints the value, returns 1 when absent
    local item
    local -a items
    IFS=';' read -ra items <<< "$1"
    for item in "${items[@]}"; do
        item="${item//[[:space:]]/}"
        if [[ "$item" == "$2="* ]]; then
            printf '%s' "${item#*=}"
            return 0
        fi
    done
    return 1
}

apps_for_env() { # $1=env ; prints the app lines that exist in this env
    local line opts envs
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        opts="$(cut -d'|' -f4 <<< "$line")"
        envs="$(opt_get "$opts" envs)" || envs=""
        if [[ -z "$envs" || ",${envs}," == *",${1},"* ]]; then printf '%s\n' "$line"; fi
    done <<< "$(load_apps)"
}

tm_init() {
    tm_load_conf
    tm_load_lang "$TM_LANG"
    tm_load_envs
}

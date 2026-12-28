#!/bin/bash
# =============================================================================
# traefik-site-maintenance - two-phase maintenance for sites published by Traefik
#   Phase 1: warning banner, popup and live countdown in the running site
#   Phase 2: maintenance page (503)
#   Emergency: maintenance page for everybody, without warning nor bypass
# A phase is active when its file exists in the Traefik dynamic directory: the
# state survives a restart of Traefik, of the containers and of the server.
# =============================================================================
set -o pipefail
umask 022

TM_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$TM_ROOT/lib/common.sh"
tm_init

RUN="$TM_ROOT/run"
ENV_NAME=""
OPT_RETURN=""; OPT_MESSAGE=""; OPT_IPS=""

# =============================================================================
# HELPERS
# =============================================================================
list_environments() {
    local e
    for e in "${ENV_NAMES[@]}"; do
        printf '  -e %-10s %s  %s\n' "$e" "${ENV_LABEL_OF[$e]}" "${ENV_DOMAIN_OF[$e]}"
    done
}

need_env() {
    [[ ${#ENV_NAMES[@]} -gt 0 ]] || die "$(t err_no_envs "$TM_ENVS_CONF")"
    [[ -n "$ENV_NAME" ]] && return 0
    if [[ ${#ENV_NAMES[@]} -eq 1 ]]; then
        ENV_NAME="${ENV_NAMES[0]}"
        return 0
    fi
    log_error "$(t err_env_required)"
    list_environments >&2
    exit 1
}

app_names() { apps_for_env "$ENV_NAME" | cut -d'|' -f1; }
# The list is read to its end: leaving early (grep -m1) prints "Broken pipe" where SIGPIPE is ignored.
app_field() { apps_for_env "$ENV_NAME" | grep "^${1}|" | sed -n 1p | cut -d'|' -f"$2"; }

warn_file()  { echo "$TM_TRAEFIK_CONFIG_DIR/maintenance-warning-${1}-${ENV_NAME}.yml"; }
final_file() { echo "$TM_TRAEFIK_CONFIG_DIR/maintenance-final-${1}-${ENV_NAME}.yml"; }
EMERGENCY_FILE="$TM_TRAEFIK_CONFIG_DIR/maintenance-emergency.yml"
COMMON_FILE="$TM_TRAEFIK_CONFIG_DIR/maintenance-common.yml"
pending_file() { echo "$RUN/pending-${ENV_NAME}"; }

# Writes stdin to a file in one step: Traefik and nginx never see half a file.
# The temporary name does not end in .yml, Traefik ignores it.
write_file() { # $1=destination
    local tmp="${1}.tmp$$"
    if ! cat > "$tmp" || ! chmod 644 "$tmp"; then
        rm -f "$tmp"
        log_error "$(t err_write "$1")"
        return 1
    fi
    if [[ -n "$TM_FILE_GROUP" ]]; then
        chgrp "$TM_FILE_GROUP" "$tmp" 2>/dev/null && chmod 664 "$tmp"
    fi
    mv -f "$tmp" "$1" || { rm -f "$tmp"; log_error "$(t err_write "$1")"; return 1; }
}

html_escape() {
    local s="$1"
    s="${s//&/&amp;}"; s="${s//</&lt;}"; s="${s//>/&gt;}"; s="${s//\"/&quot;}"; s="${s//\'/&#39;}"
    printf '%s' "$s"
}

dc() { (cd "$TM_ROOT" && docker compose "$@"); }

container_healthy() {
    [[ "$(docker inspect -f '{{.State.Health.Status}}' "$1" 2>/dev/null)" == "healthy" ]]
}

ensure_container() { # $1=container $2=compose service ; waits until it answers
    [[ -f "$TM_ROOT/.env" ]] || { log_error "$(t err_not_generated)"; return 1; }
    local i
    container_healthy "$1" && return 0
    log_info "$(t starting_container "$1")"
    dc up -d "$2" || return 1
    for i in {1..30}; do
        container_healthy "$1" && return 0
        sleep 1
    done
    log_error "$(t err_container "$1")"
    return 1
}

# Applications of the same group (option group=NAME) always switch together.
resolve_targets() { # $1=target ("", all, or app) ; prints app names
    if [[ -z "$1" || "$1" == "all" ]]; then
        app_names
        return 0
    fi
    if ! app_names | grep -qxF -- "$1"; then
        log_error "$(t err_unknown_app "$1" "$ENV_NAME")"
        return 1
    fi
    local group name opts
    group="$(opt_get "$(app_field "$1" 4)" group)" || { echo "$1"; return 0; }
    while IFS='|' read -r name _ _ opts; do
        [[ "$(opt_get "$opts" group)" == "$group" ]] && echo "$name"
    done <<< "$(apps_for_env "$ENV_NAME")"
    return 0
}

# --- time --------------------------------------------------------------------
# Prints an epoch from a duration in minutes ("15") or a time of day ("22:30",
# in TM_TIMEZONE, the next one to come).
parse_when() {
    local now epoch
    now="$(date +%s)"
    if [[ "$1" =~ ^[0-9]{1,4}$ ]]; then
        echo $((now + 10#$1 * 60))
        return 0
    fi
    if [[ "$1" =~ ^([01]?[0-9]|2[0-3]):[0-5][0-9]$ ]]; then
        epoch="$(TZ="$TM_TIMEZONE" date -d "$1" +%s)" || return 1
        if ((epoch <= now)); then epoch="$(TZ="$TM_TIMEZONE" date -d "tomorrow $1" +%s)"; fi
        echo "$epoch"
        return 0
    fi
    log_error "$(t err_bad_time "$1")"
    return 1
}

show_time() { # $1=epoch ; "18:30", with the date when it is not today
    if [[ "$(TZ="$TM_TIMEZONE" date -d "@$1" +%F)" == "$(TZ="$TM_TIMEZONE" date +%F)" ]]; then
        TZ="$TM_TIMEZONE" date -d "@$1" +%H:%M
    else
        TZ="$TM_TIMEZONE" date -d "@$1" "+${WEB[DATE_FORMAT]}"
    fi
}

# =============================================================================
# TRAEFIK DYNAMIC FILES
# =============================================================================
env_domain() { # domain as written in the rules: literal, or resolved by Traefik
    if [[ -n "${ENV_VAR_OF[$ENV_NAME]}" ]]; then
        printf '{{env "%s"}}' "${ENV_VAR_OF[$ENV_NAME]}"
    else
        printf '%s' "${ENV_DOMAIN_OF[$ENV_NAME]}"
    fi
}

# Target: "host", "host/Prefix" or "/Prefix" (= "{domain}/Prefix").
target_rule() { # $1=comma separated targets
    local rule="" target host path one
    local -a targets
    IFS=',' read -ra targets <<< "${1//[[:space:]]/}"
    for target in "${targets[@]}"; do
        [[ "$target" == /* ]] && target="{domain}$target"
        host="${target%%/*}"; path=""
        [[ "$target" == */* ]] && path="/${target#*/}"
        one="Host(\`${host//\{domain\}/$(env_domain)}\`)"
        if [[ "$host" == "{domain}" && "$TM_WWW_ALIAS" == "yes" ]]; then
            one="($one || Host(\`www.$(env_domain)\`))"
        fi
        # Not PathPrefix(`/App`) alone: it would also match /Application.
        [[ -n "$path" ]] && one="($one && (Path(\`$path\`) || PathPrefix(\`$path/\`)))"
        rule+="${rule:+ || }$one"
    done
    printf '(%s)' "$rule"
}

bypass_rule() { # $1=addresses ; prints " && !(...)" or nothing
    local ip rule=""
    for ip in ${1//,/ }; do
        if [[ -n "$TM_CLIENT_IP_HEADER" ]]; then
            rule+="${rule:+ || }Header(\`$TM_CLIENT_IP_HEADER\`, \`$ip\`)"
        else
            rule+="${rule:+ || }ClientIP(\`$ip\`)"
        fi
    done
    [[ -n "$rule" ]] && printf ' && !(%s)' "$rule"
    return 0
}

yaml_router() { # $1=name $2=rule $3=priority $4=service $5=middleware (optional)
    local ep
    printf "    %s:\n      rule: '%s'\n      priority: %s\n      service: %s\n      entryPoints:\n" "$1" "$2" "$3" "$4"
    for ep in $TM_ENTRYPOINTS; do printf '        - %s\n' "$ep"; done
    [[ -n "${5:-}" ]] && printf '      middlewares:\n        - %s\n' "$5"
    if [[ "$TM_TLS" == "yes" ]]; then
        if [[ -n "$TM_CERTRESOLVER" && "$2" == *"Host("* ]]; then
            printf '      tls:\n        certResolver: %s\n' "$TM_CERTRESOLVER"
        else
            printf '      tls: {}\n'
        fi
    fi
    return 0
}

yaml_key_middleware() { # $1=middleware name $2=application key
    printf '  middlewares:\n    %s:\n      headers:\n        customRequestHeaders:\n          X-Tm-App: "%s"\n' "$1" "$2"
}

# State kept as comments. The message is in base64: Traefik runs every file
# through a template engine, a "{{" in the text would break it.
yaml_state() { # $1=mode $2=end $3=return $4=message
    printf '# GENERATED by maintenance.sh - do not edit\n# tm-mode: %s\n# tm-end: %s\n# tm-return: %s\n# tm-message: %s\n' \
        "$1" "$2" "$3" "$(printf '%s' "$4" | base64 -w0)"
}

state_of() { # $1=file $2=field
    [[ -f "$1" ]] || return 0
    local v
    v="$(sed -n "s/^# tm-$2: //p" "$1" | head -1)"
    if [[ "$2" == "message" ]]; then printf '%s' "$v" | base64 -d; else printf '%s' "$v"; fi
}

write_warning() { # $1=app $2=end $3=return $4=message
    local id="maintenance-warning-${1}-${ENV_NAME}"
    {
        yaml_state warning "$2" "$3" "$4"
        printf 'http:\n  routers:\n'
        yaml_router "$id" "$(target_rule "$(app_field "$1" 2)") && !Header(\`X-Tm-Relay\`, \`1\`)" \
            "$TM_ROUTER_PRIORITY" "maintenance-relay" "$id"
        yaml_key_middleware "$id" "${1}-${ENV_NAME}"
    } | write_file "$(warn_file "$1")"
}

write_final() { # $1=app $2=mode $3=return $4=message $5=bypass addresses
    local id="maintenance-final-${1}-${ENV_NAME}"
    {
        yaml_state "$2" "" "$3" "$4"
        printf '# tm-bypass: %s\n' "$5"
        printf 'http:\n  routers:\n'
        yaml_router "$id" "$(target_rule "$(app_field "$1" 2)")$(bypass_rule "$5")" \
            "$((TM_ROUTER_PRIORITY + 1))" "maintenance-page" "$id"
        yaml_key_middleware "$id" "${1}-${ENV_NAME}"
    } | write_file "$(final_file "$1")"
}

write_emergency() { # $1=return $2=message ; every request, whatever the host
    {
        yaml_state emergency "" "$1" "$2"
        printf 'http:\n  routers:\n'
        yaml_router maintenance-emergency "PathPrefix(\`/\`)" "$((TM_ROUTER_PRIORITY + 10))" \
            maintenance-page maintenance-emergency
        yaml_key_middleware maintenance-emergency _emergency
    } | write_file "$EMERGENCY_FILE"
}

# Permanent file: the two services, the style sheets and the automatic page.
write_common() {
    {
        printf '# GENERATED by maintenance.sh - do not edit\nhttp:\n  routers:\n'
        yaml_router maintenance-assets-page "PathPrefix(\`/.tm/p/\`)" "$((TM_ROUTER_PRIORITY + 20))" maintenance-page
        yaml_router maintenance-assets-relay "PathPrefix(\`/.tm/w/\`)" "$((TM_ROUTER_PRIORITY + 20))" maintenance-relay
        printf '  services:\n'
        printf '    maintenance-page:\n      loadBalancer:\n        servers:\n          - url: "http://%s:8080"\n' "$TM_PAGE_CONTAINER"
        printf '    maintenance-relay:\n      loadBalancer:\n        servers:\n          - url: "http://%s:8080"\n' "$TM_RELAY_CONTAINER"
        if [[ "$TM_AUTO_PAGE" == "yes" ]]; then
            printf '  middlewares:\n    maintenance-auto:\n      errors:\n        status: ["502", "504"]\n'
            printf '        service: maintenance-page\n        query: "/.tm/auto"\n'
        fi
    } | write_file "$COMMON_FILE"
}

# =============================================================================
# TEXTS SERVED BY NGINX (run/data), derived from the active files
# =============================================================================
app_label() { local d; d="$(app_field "$1" 3)"; html_escape "${d:-$1}"; }

# Applications named to the visitors: those of the group, or every one in the
# same state with TM_LIST_ALL=yes (internal names become public).
listed_apps() { # $1=app $2=warning|final
    local a out="" list f
    if [[ "$TM_LIST_ALL" == "yes" ]]; then list="$(app_names)"; else list="$(resolve_targets "$1")"; fi
    for a in $list; do
        if [[ "$2" == "warning" ]]; then f="$(warn_file "$a")"; else f="$(final_file "$a")"; fi
        [[ -f "$f" ]] && out+="${out:+, }$(app_label "$a")"
    done
    printf '%s' "$out"
}

render_warning() { # $1=app
    local f end msg back at left extra=""
    f="$(warn_file "$1")"
    end="$(state_of "$f" end)"; back="$(state_of "$f" return)"; msg="$(state_of "$f" message)"
    at="$(show_time "$end")"
    left="<span class=\"tm-left\"> (${WEB[IN]} <strong class=\"tm-count\"></strong>)</span>"
    [[ -n "$msg" ]] && extra+="<p>$(html_escape "$msg")</p>"
    [[ -n "$back" ]] && extra+="<p>${WEB[RETURN]} <strong>$(show_time "$back")</strong></p>"
    {
        printf '%s\n' "$end"
        printf '<link rel="stylesheet" href="/.tm/w/banner.css"><link rel="stylesheet" href="/.tm/w/countdown.css?f=%s">' "$end"
        printf '<input type="checkbox" class="tm-check" id="tm-hide" aria-label="%s">' "${WEB[CLOSE]}"
        printf '<div id="tm-banner" role="status"><span>%s <strong>%s</strong>%s</span><label for="tm-hide" title="%s">&#215;</label></div>\n' \
            "${WEB[BANNER]}" "$at" "$left" "${WEB[CLOSE]}"
        printf '<input type="checkbox" class="tm-check" id="tm-seen" aria-label="%s">' "${WEB[BUTTON]}"
        printf '<div id="tm-popup" role="dialog" aria-labelledby="tm-title"><div><h2 id="tm-title">%s</h2>' "${WEB[POPUP_TITLE]}"
        printf '<p>%s <strong>%s</strong>%s.</p><p>%s</p>%s<p class="tm-apps">%s %s</p>' \
            "${WEB[POPUP_TEXT]}" "$at" "$left" "${WEB[POPUP_ADVICE]}" "$extra" "${WEB[APPS]}" "$(listed_apps "$1" warning)"
        printf '<label for="tm-seen">%s</label></div></div>\n' "${WEB[BUTTON]}"
    } | write_file "$RUN/data/warning-${1}-${ENV_NAME}"
}

render_page() { # $1=key $2=title $3=text $4=return $5=message $6=applications
    local content k
    local -A V=(
        [LANG]="$TM_LANG" [TITLE]="$2" [TEXT]="$3" [REFRESH]="${WEB[REFRESH]}"
        [TITLE_SUFFIX]="" [LOGO]="" [MESSAGE]="" [RETURN]="" [APPS]="" [SUPPORT]="" [SIGNATURE]=""
    )
    local org mail
    org="$(html_escape "$TM_ORG_NAME")"; mail="$(html_escape "$TM_SUPPORT_EMAIL")"
    [[ -n "$org" ]] && V[TITLE_SUFFIX]=" - $org" && V[SIGNATURE]="<p class=\"sign\">$org</p>"
    [[ -n "$mail" ]] && V[SUPPORT]="<p class=\"small\">${WEB[SUPPORT]} <a href=\"mailto:$mail\">$mail</a></p>"
    [[ -n "$TM_LOGO_FILE" ]] && V[LOGO]="<img class=\"logo\" src=\"/.tm/p/logo.${TM_LOGO_FILE##*.}\" alt=\"$org\">"
    [[ -n "$5" ]] && V[MESSAGE]="<p class=\"message\">$(html_escape "$5")</p>"
    [[ -n "$4" ]] && V[RETURN]="<p class=\"return\">${WEB[RETURN]} $(show_time "$4")</p>"
    [[ -n "$6" ]] && V[APPS]="<p class=\"apps\">${WEB[APPS]} $6</p>"
    content="$(< "$TM_ROOT/templates/page.html.tpl")"
    # Free texts last, so that a "@@...@@" they might contain is not replaced.
    for k in LANG TITLE_SUFFIX TITLE TEXT REFRESH LOGO SUPPORT RETURN SIGNATURE APPS MESSAGE; do
        content="${content//@@$k@@/${V[$k]}}"
    done
    printf '%s\n%s\n' "$4" "$content" | write_file "$RUN/data/page-$1"
}

render_env() { # texts of every application of the current environment
    local app f
    [[ -d "$RUN/data" ]] || { log_error "$(t err_not_generated)"; return 1; }
    rm -f "$RUN/data/"{page,warning}-*-"$ENV_NAME"
    for app in $(app_names); do
        [[ -f "$(warn_file "$app")" ]] && { render_warning "$app" || return 1; }
        f="$(final_file "$app")"
        if [[ -f "$f" ]]; then
            render_page "${app}-${ENV_NAME}" "${WEB[TITLE]}" "${WEB[TEXT]}" "$(state_of "$f" return)" \
                "$(state_of "$f" message)" "$(listed_apps "$app" final)" || return 1
        fi
    done
}

render_emergency() {
    render_page _emergency "${WEB[TITLE]}" "${WEB[TEXT]}" "$(state_of "$EMERGENCY_FILE" return)" \
        "$(state_of "$EMERGENCY_FILE" message)" ""
}

# =============================================================================
# GENERATION
# =============================================================================
generate_static() {
    local d conf allow="" tls="" scheme="${TM_RELAY_URL%%://*}" host="${TM_RELAY_URL#*://}"
    for d in "$RUN" "$RUN"/{relay,page,data,assets}; do
        [[ -d "$d" ]] && continue
        mkdir "$d" || return 1
        if [[ -n "$TM_FILE_GROUP" ]]; then chgrp "$TM_FILE_GROUP" "$d"; chmod 2775 "$d"; fi
    done
    if [[ -n "$TM_TRAEFIK_IP" ]]; then
        allow="            allow $TM_TRAEFIK_IP;"$'\n'"            deny all;"
    fi
    if [[ "$scheme" == "https" ]]; then
        # shellcheck disable=SC2016
        tls='            proxy_ssl_server_name on;
            proxy_ssl_name $host;
            proxy_ssl_protocols TLSv1.2 TLSv1.3;'
        if [[ "$TM_RELAY_TLS_VERIFY" == "yes" ]]; then
            tls+='
            proxy_ssl_verify on;
            proxy_ssl_verify_depth 4;
            proxy_ssl_trusted_certificate /etc/ssl/certs/ca-certificates.crt;'
        fi
    fi
    conf="$(< "$TM_ROOT/templates/relay.conf.tpl")"
    conf="${conf//@@RESOLVER@@/$TM_NGINX_RESOLVER}"
    conf="${conf//@@RELAY_SCHEME@@/$scheme}"
    conf="${conf//@@RELAY_HOST@@/${host%/}}"
    conf="${conf//@@ALLOW@@/$allow}"
    conf="${conf//@@RELAY_TLS@@/$tls}"
    printf '%s\n' "$conf" | write_file "$RUN/relay/nginx.conf" || return 1
    write_file "$RUN/page/nginx.conf" < "$TM_ROOT/templates/page.conf.tpl" || return 1

    conf="$(< "$TM_ROOT/templates/page.css.tpl")"
    conf="${conf//@@PRIMARY@@/$TM_COLOR_PRIMARY}"
    conf="${conf//@@ACCENT@@/$TM_COLOR_ACCENT}"
    rm -f "$RUN/assets/"logo.*
    printf '%s\n' "$conf" | write_file "$RUN/assets/page.css" || return 1
    if [[ -n "$TM_LOGO_FILE" ]]; then
        write_file "$RUN/assets/logo.${TM_LOGO_FILE##*.}" < "$TM_LOGO_FILE" || return 1
    fi

    printf 'TM_NGINX_IMAGE=%s\nTM_DOCKER_NETWORK=%s\nTM_RELAY_CONTAINER=%s\nTM_PAGE_CONTAINER=%s\nTM_RELAY_IP=%s\n' \
        "$TM_NGINX_IMAGE" "$TM_DOCKER_NETWORK" "$TM_RELAY_CONTAINER" "$TM_PAGE_CONTAINER" "$TM_RELAY_IP" \
        | write_file "$TM_ROOT/.env" || return 1

    render_page _auto "${WEB[AUTO_TITLE]}" "${WEB[AUTO_TEXT]}" "" "" "" && render_emergency
}

# Rewrites the active files after a change of configuration, state unchanged.
# Files of applications removed from apps.conf are deleted.
rewrite_active() {
    local f app e keep="$ENV_NAME"
    for e in "${ENV_NAMES[@]}"; do
        ENV_NAME="$e"
        for f in "$TM_TRAEFIK_CONFIG_DIR"/maintenance-{warning,final}-*-"$e".yml; do
            [[ -f "$f" ]] || continue
            app="${f##*/maintenance-}"; app="${app#*-}"; app="${app%-"$e".yml}"
            if ! app_names | grep -qxF -- "$app"; then
                log_warn "$(t stale_file "$f")"
                rm -f "$f"
            elif [[ "$f" == "$(warn_file "$app")" ]]; then
                write_warning "$app" "$(state_of "$f" end)" "$(state_of "$f" return)" "$(state_of "$f" message)" || return 1
            else
                write_final "$app" "$(state_of "$f" mode)" "$(state_of "$f" return)" "$(state_of "$f" message)" \
                    "$(state_of "$f" bypass)" || return 1
            fi
        done
        render_env || return 1
    done
    if [[ -f "$EMERGENCY_FILE" ]]; then
        write_emergency "$(state_of "$EMERGENCY_FILE" return)" "$(state_of "$EMERGENCY_FILE" message)" || return 1
    fi
    ENV_NAME="$keep"
}

cmd_generate() {
    title "$(t title_generate)"
    cmd_check quiet || die "$(t err_check)"
    if ! generate_static || ! write_common || ! rewrite_active; then exit 1; fi
    log_ok "$(t generated)"
}

cmd_reload() {
    cmd_generate
    dc up -d --force-recreate || die "$(t err_compose)"
    ensure_container "$TM_RELAY_CONTAINER" relay || exit 1
    ensure_container "$TM_PAGE_CONTAINER" page || exit 1
    log_ok "$(t reload_done)"
}

# =============================================================================
# CONTROL: what does Traefik really answer?
# =============================================================================
first_url() { # $1=app ; "host/path" of its first target, empty when unknown
    local target domain="${ENV_DOMAIN_OF[$ENV_NAME]}"
    target="$(app_field "$1" 2)"; target="${target%%,*}"; target="${target//[[:space:]]/}"
    [[ "$target" == /* ]] && target="{domain}$target"
    [[ "$target" == *"{domain}"* && -z "$domain" ]] && return 0
    printf '%s' "${target//\{domain\}/$domain}"
}

# Prints "<status> <origin>": origin = page, relay or site.
probe() { # $1=host/path ; extra arguments are passed to curl
    local url="$1" out code origin
    shift
    [[ "$url" == */* ]] || url+="/"
    out="$(docker exec "$TM_PAGE_CONTAINER" curl -sk -m 5 -o /dev/null -D - "$@" \
        --connect-to "::${TM_RELAY_URL#*://}" "${TM_RELAY_URL%%://*}://$url" 2>/dev/null | tr -d '\r')"
    code="$(sed -n 's/^HTTP[^ ]* \([0-9]*\).*/\1/p' <<< "$out" | tail -1)"
    origin="$(sed -n 's/^[Xx]-[Tt]m: \([a-z]*\)$/\1/p' <<< "$out" | tail -1)"
    echo "${code:-000} ${origin:-site}"
}

wait_applied() { # $1=app $2=expected origin ; Traefik applies a file within 2 s
    local url i origin
    url="$(first_url "$1")"
    [[ -z "$url" ]] && return 0
    ensure_container "$TM_PAGE_CONTAINER" page || return 1
    for i in {1..15}; do
        origin="$(probe "$url")"; origin="${origin#* }"
        # Site open but not answering: automatic page.
        [[ "$origin" == "$2" || ( "$origin" == auto && "$2" != page ) ]] && return 0
        sleep 1
    done
    log_error "$(t err_not_applied "$1" "$2" "$(probe "$url")")"
    return 1
}

verify_all() { # $1=expected origin, then the applications
    local want="$1" app rc=0
    shift
    for app in "$@"; do wait_applied "$app" "$want" || rc=1; done
    return $rc
}

# =============================================================================
# SWITCHES
# =============================================================================
start_warning() { # $1=end, then the applications ; a running countdown is kept
    local end="$1" app
    shift
    ensure_container "$TM_RELAY_CONTAINER" relay || exit 1
    for app in "$@"; do
        if [[ -f "$(final_file "$app")" ]]; then
            log_info "$(t already_final "$app")"
        elif [[ -f "$(warn_file "$app")" ]]; then
            log_info "$(t already_warning "$app" "$(show_time "$(state_of "$(warn_file "$app")" end)")")"
        else
            write_warning "$app" "$end" "$RETURN_EPOCH" "$OPT_MESSAGE" || exit 1
            log_ok "$(t warning_on "$app" "$(show_time "$end")")"
        fi
    done
    render_env || exit 1
}

switch_final() { # $1=mode, then the applications
    local mode="$1" app f back msg ips=""
    shift
    [[ "$mode" == "maintenance" ]] && ips="${OPT_IPS:-$TM_BYPASS_IPS}"
    for app in "$@"; do
        f="$(warn_file "$app")"
        # Return time and message given with the warning are kept.
        back="${RETURN_EPOCH:-$(state_of "$f" return)}"; msg="${OPT_MESSAGE:-$(state_of "$f" message)}"
        write_final "$app" "$mode" "$back" "$msg" "$ips" || exit 1
        rm -f "$f"
        log_ok "$(t final_on "$app")"
    done
    render_env || exit 1
}

countdown() { # $1=end (epoch) $2=message key
    local left
    while left=$(($1 - $(date +%s))) && ((left > 0)); do
        if [[ -t 1 ]]; then printf '\r    %s ' "$(t "$2" "$((left / 60))" "$((left % 60))")"; fi
        sleep 1
    done
    echo ""
}

# Phase 2, with the applications flagged grace=yes (APIs) switched later so that
# the requests already started (payments...) can complete.
apply_phase2() { # applications
    local app end
    local -a now=() later=()
    for app in "$@"; do
        if [[ "$TM_GRACE_MINUTES" -gt 0 && "$(opt_get "$(app_field "$app" 4)" grace)" == "yes" \
            && ! -f "$(final_file "$app")" ]]; then
            later+=("$app")
        else
            now+=("$app")
        fi
    done
    [[ ${#now[@]} -gt 0 ]] && switch_final maintenance "${now[@]}"
    if [[ ${#later[@]} -gt 0 ]]; then
        end=$(($(date +%s) + TM_GRACE_MINUTES * 60))
        printf '%s %s\n' "$end" "${later[*]}" | write_file "$(pending_file)" || exit 1
        log_info "$(t grace_info "$TM_GRACE_MINUTES" "${later[*]}")"
        countdown "$end" countdown_grace
        # Return to normal, or another maintenance, requested in the meantime.
        if [[ "$(cat "$(pending_file)" 2>/dev/null)" != "$end ${later[*]}" ]]; then
            log_warn "$(t cancelled_meanwhile)"
            return 0
        fi
        rm -f "$(pending_file)"
        switch_final maintenance "${later[@]}"
    fi
    verify_all page "$@"
}

read_targets() { # $1=target ; fills TARGETS
    local list
    list="$(resolve_targets "$1")" || exit 1
    [[ -n "$list" ]] || die "$(t err_no_apps "$TM_APPS_CONF")"
    mapfile -t TARGETS <<< "$list"
}

read_options() { # fills RETURN_EPOCH, validates the free texts
    local ip
    RETURN_EPOCH=""
    if [[ -n "$OPT_RETURN" ]]; then RETURN_EPOCH="$(parse_when "$OPT_RETURN")" || exit 1; fi
    OPT_MESSAGE="${OPT_MESSAGE//[$'\r\n\t']/ }"
    for ip in ${OPT_IPS//,/ }; do
        [[ "$ip" =~ ^[0-9a-fA-F.:/]+$ ]] || die "$(t err_bad_ip "$ip")"
    done
}

# =============================================================================
# COMMANDS
# =============================================================================
cmd_warning_on() { # $1=target $2=when
    local end
    read_targets "$1"
    end="$(parse_when "${2:-$TM_WARNING_MINUTES}")" || exit 1
    title "$(t title_warning "${ENV_LABEL_OF[$ENV_NAME]}")"
    start_warning "$end" "${TARGETS[@]}"
    log_info "$(t warning_only)"
    for app in "${TARGETS[@]}"; do
        [[ -f "$(warn_file "$app")" ]] && { wait_applied "$app" relay || exit 1; }
    done
    return 0
}

cmd_warning_off() {
    local app
    read_targets "$1"
    for app in "${TARGETS[@]}"; do
        [[ -f "$(warn_file "$app")" ]] || continue
        rm -f "$(warn_file "$app")" || exit 1
        log_ok "$(t warning_off "$app")"
    done
    render_env
}

cmd_maintenance_on() {
    read_targets "$1"
    title "$(t title_final "${ENV_LABEL_OF[$ENV_NAME]}")"
    ensure_container "$TM_PAGE_CONTAINER" page || exit 1
    apply_phase2 "${TARGETS[@]}" || exit 1
}

cmd_maintenance_off() {
    local app
    local -a open=()
    read_targets "$1"
    if varnish_needed "${TARGETS[@]}"; then restart_varnish || die "$(t varnish_abort)"; fi
    for app in "${TARGETS[@]}"; do
        [[ -f "$(final_file "$app")" ]] || continue
        rm -f "$(final_file "$app")" || exit 1
        open+=("$app")
        log_ok "$(t final_off "$app")"
    done
    rm -f "$(pending_file)"
    render_env || exit 1
    if [[ -f "$EMERGENCY_FILE" ]]; then
        log_warn "$(t emergency_still)"
    elif [[ ${#open[@]} -gt 0 ]]; then
        for app in "${open[@]}"; do
            [[ -f "$(warn_file "$app")" ]] || wait_applied "$app" site || exit 1
        done
    fi
    return 0
}

cmd_all_off() {
    title "$(t title_all_off "${ENV_LABEL_OF[$ENV_NAME]}")"
    cmd_warning_off all
    cmd_maintenance_off all
    [[ -f "$EMERGENCY_FILE" ]] || log_ok "$(t all_off_done "${ENV_LABEL_OF[$ENV_NAME]}")"
}

# The files are written BEFORE anything else: if a container or Docker is in
# trouble, the sites are closed anyway (error 502 instead of the page).
cmd_emergency_on() { # $1=target ; without target: everything behind this Traefik
    local rc=0 app
    title "$(t title_emergency)"
    if [[ -z "$1" || "$1" == "all" ]]; then
        write_emergency "$RETURN_EPOCH" "$OPT_MESSAGE" || exit 1
        [[ -f "$COMMON_FILE" ]] || write_common || exit 1
        log_ok "$(t emergency_on_all)"
        render_emergency
        mapfile -t TARGETS < <(app_names)
    else
        read_targets "$1"
        switch_final emergency "${TARGETS[@]}"
    fi
    ensure_container "$TM_PAGE_CONTAINER" page || rc=1
    for app in "${TARGETS[@]}"; do
        [[ -n "$app" ]] || continue
        if wait_applied "$app" page; then log_ok "$(t closed "$app")"; else rc=1; fi
    done
    [[ $rc -eq 0 ]] || die "$(t emergency_check)"
}

cmd_emergency_off() {
    local e f want rc=0
    rm -f "$EMERGENCY_FILE" || exit 1
    for e in "${ENV_NAMES[@]}"; do
        ENV_NAME="$e"
        for f in $(app_names); do
            f="$(final_file "$f")"
            [[ "$(state_of "$f" mode)" == "emergency" ]] && { rm -f "$f" || exit 1; }
        done
        render_env || exit 1
    done
    render_emergency
    for e in "${ENV_NAMES[@]}"; do
        ENV_NAME="$e"
        for f in $(app_names); do
            if [[ -f "$(final_file "$f")" ]]; then want=page; elif [[ -f "$(warn_file "$f")" ]]; then want=relay; else want=site; fi
            wait_applied "$f" "$want" || rc=1
        done
    done
    [[ $rc -eq 0 ]] || exit 1
    log_ok "$(t emergency_off)"
}

cmd_auto() { # $1=target $2=when
    local app end own
    local -a go=()
    read_targets "$1"
    end="$(parse_when "${2:-$TM_WARNING_MINUTES}")" || exit 1
    title "$(t title_auto "${ENV_LABEL_OF[$ENV_NAME]}" "$(show_time "$end")")"
    ensure_container "$TM_PAGE_CONTAINER" page || exit 1
    start_warning "$end" "${TARGETS[@]}"
    for app in "${TARGETS[@]}"; do
        [[ -f "$(warn_file "$app")" ]] && { wait_applied "$app" relay || exit 1; }
    done
    countdown "$end" countdown_warning
    # Only the applications whose warning is still the one started here: a
    # warning lifted (all-off) or restarted meanwhile is left alone.
    for app in "${TARGETS[@]}"; do
        own="$(state_of "$(warn_file "$app")" end)"
        [[ -n "$own" && "$own" -le "$end" ]] && go+=("$app")
    done
    if [[ ${#go[@]} -eq 0 ]]; then
        log_warn "$(t cancelled_meanwhile)"
        return 0
    fi
    apply_phase2 "${go[@]}" || exit 1
}

cmd_auto_bg() { # $1=target $2=when
    local log
    local -a args=()
    read_targets "$1"
    parse_when "${2:-$TM_WARNING_MINUTES}" >/dev/null || exit 1
    log="$TM_LOG_DIR/auto-${ENV_NAME}.log"
    mkdir -p "$TM_LOG_DIR" || exit 1
    : > "$log" || die "$(t err_write "$log")"
    [[ -n "$OPT_RETURN" ]] && args+=(--return "$OPT_RETURN")
    [[ -n "$OPT_MESSAGE" ]] && args+=(--message "$OPT_MESSAGE")
    [[ -n "$OPT_IPS" ]] && args+=(--ip "$OPT_IPS")
    setsid nohup "$TM_ROOT/maintenance.sh" -e "$ENV_NAME" auto "${1:-all}" "${2:-$TM_WARNING_MINUTES}" "${args[@]}" \
        > "$log" 2>&1 < /dev/null &
    log_ok "$(t bg_started "$log")"
    t bg_cancel "$0" "$ENV_NAME"
    echo ""
}

cmd_status() {
    local app st c f end apps
    title "$(t title_status "${ENV_LABEL_OF[$ENV_NAME]}")"
    for c in "$TM_RELAY_CONTAINER" "$TM_PAGE_CONTAINER"; do
        if container_healthy "$c"; then st="${GREEN}OK${NC}"; else st="${YELLOW}$(t stopped)${NC}"; fi
        printf '  %-28s %s\n' "$c" "$st"
    done
    echo ""
    [[ -f "$EMERGENCY_FILE" ]] && printf '  %s\n\n' "${RED}$(t emergency_active)${NC}"
    if [[ -f "$(pending_file)" ]]; then
        read -r end apps < "$(pending_file)"
        printf '  %s\n\n' "${CYAN}$(t pending "$apps" "$(show_time "$end")")${NC}"
    fi
    for app in $(app_names); do
        st="${GREEN}OK${NC}"
        f="$(final_file "$app")"
        if [[ -f "$f" ]]; then
            st="${RED}$(state_of "$f" mode | tr '[:lower:]' '[:upper:]')${NC}"
            end="$(state_of "$f" return)"
            [[ -n "$end" ]] && st+=" ($(t status_return "$(show_time "$end")"))"
        elif [[ -f "$(warn_file "$app")" ]]; then
            st="${YELLOW}WARNING${NC} ($(t status_until "$(show_time "$(state_of "$(warn_file "$app")" end)")"))"
        fi
        printf '  %-28s %s\n' "$app" "$st"
    done
    echo ""
}

cmd_test() {
    local app url res rc=0
    title "$(t title_test)"
    ensure_container "$TM_PAGE_CONTAINER" page || exit 1
    for app in $(app_names); do
        url="$(first_url "$app")"
        if [[ -z "$url" ]]; then printf '  %-28s -\n' "$app"; continue; fi
        res="$(probe "$url")"
        case "$res" in
            000*|404*|502*|504*) res="${RED}$res${NC}"; rc=1 ;;
            *) res="${GREEN}$res${NC}" ;;
        esac
        printf '  %-28s %-34s %s\n' "$app" "$url" "$res"
    done
    echo ""
    return $rc
}

# --- Varnish (optional) ------------------------------------------------------
varnish_needed() { # applications
    [[ "$TM_VARNISH_ENABLED" == "yes" ]] || return 1
    local app
    for app in "$@"; do
        [[ "$(opt_get "$(app_field "$app" 4)" varnish)" == "yes" && -f "$(final_file "$app")" ]] && return 0
    done
    return 1
}

restart_varnish() {
    log_info "$(t varnish_restart "$TM_VARNISH_CONTAINER")"
    docker restart "$TM_VARNISH_CONTAINER" >/dev/null || return 1
    local end=$(($(date +%s) + TM_VARNISH_STABLE_SECONDS))
    while (($(date +%s) < end)); do
        sleep 1
        [[ "$(docker inspect -f '{{.State.Status}} {{.State.Restarting}}' "$TM_VARNISH_CONTAINER")" == "running false" ]] \
            || return 1
    done
    log_ok "$(t varnish_ok)"
}

# --- check: validates the configuration, changes nothing ---------------------
cmd_check() { # $1=quiet: only the problems
    local errors=0 quiet="${1:-}" e name targets desc opts target item seen="|" count=0 key
    local -a list
    [[ -z "$quiet" ]] && title "$(t title_check)"
    ok()   { [[ -n "$quiet" ]] || printf '  %s    %s\n' "${GREEN}OK${NC}" "$1"; }
    bad()  { printf '  %s  %s\n' "${RED}FAIL${NC}" "$1"; errors=$((errors + 1)); }
    note() { [[ -n "$quiet" ]] || printf '  %s  %s\n' "${YELLOW}WARN${NC}" "$1"; }

    # Values that end up in nginx, YAML or CSS files.
    match() { # $1=variable $2=regex
        [[ "${!1}" =~ $2 ]] || bad "$(t chk_value "$1" "${!1}")"
    }
    for key in TM_TLS TM_WWW_ALIAS TM_AUTO_PAGE TM_LIST_ALL TM_VARNISH_ENABLED TM_RELAY_TLS_VERIFY; do match "$key" '^(yes|no)$'; done
    for key in TM_ROUTER_PRIORITY TM_WARNING_MINUTES TM_GRACE_MINUTES TM_VARNISH_STABLE_SECONDS; do match "$key" '^[0-9]{1,8}$'; done
    for key in TM_RELAY_CONTAINER TM_PAGE_CONTAINER TM_DOCKER_NETWORK TM_VARNISH_CONTAINER TM_TRAEFIK_CONTAINER; do match "$key" '^[a-zA-Z0-9][a-zA-Z0-9_.-]*$'; done
    for key in TM_COLOR_PRIMARY TM_COLOR_ACCENT; do match "$key" '^#[0-9a-fA-F]{3,8}$'; done
    match TM_RELAY_IP '^[0-9]{1,3}(\.[0-9]{1,3}){3}$'
    match TM_TRAEFIK_IP '^([0-9]{1,3}(\.[0-9]{1,3}){3})?$'
    match TM_NGINX_RESOLVER '^[0-9a-fA-F.:]+$'
    match TM_RELAY_URL '^https?://[a-zA-Z0-9_.-]+:[0-9]+$'
    match TM_ENTRYPOINTS '^[a-zA-Z0-9_-]+( [a-zA-Z0-9_-]+)*$'
    match TM_CERTRESOLVER '^[a-zA-Z0-9_-]*$'
    match TM_CLIENT_IP_HEADER '^[a-zA-Z0-9-]*$'
    match TM_BYPASS_IPS '^[0-9a-fA-F.:/, ]*$'
    match TM_NGINX_IMAGE '^[a-zA-Z0-9][a-zA-Z0-9_./:@-]*$'
    match TM_SUPPORT_EMAIL '^([^[:space:]@]+@[^[:space:]@]+)?$'
    [[ "$TM_NGINX_IMAGE" == *@sha256:* ]] || note "$(t chk_digest)"
    TZ="$TM_TIMEZONE" date >/dev/null
    [[ "$TM_TIMEZONE" == "UTC" || -f "/usr/share/zoneinfo/$TM_TIMEZONE" ]] || bad "$(t chk_value TM_TIMEZONE "$TM_TIMEZONE")"
    if [[ -n "$TM_LOGO_FILE" ]]; then
        [[ -f "$TM_LOGO_FILE" && "$TM_LOGO_FILE" =~ \.(svg|png|jpg|jpeg|webp)$ ]] || bad "$(t chk_value TM_LOGO_FILE "$TM_LOGO_FILE")"
    fi

    [[ ${#ENV_NAMES[@]} -gt 0 ]] || bad "$(t err_no_envs "$TM_ENVS_CONF")"
    for e in "${ENV_NAMES[@]}"; do
        if [[ ! "$e" =~ ^[a-z0-9_]+$ || ! "${ENV_DOMAIN_OF[$e]}" =~ ^[a-zA-Z0-9.-]*$ || ! "${ENV_VAR_OF[$e]}" =~ ^[A-Za-z0-9_]*$ \
            || -z "${ENV_DOMAIN_OF[$e]}${ENV_VAR_OF[$e]}" ]]; then
            bad "$(t chk_env "$e")"
        else
            ok "$e: ${ENV_DOMAIN_OF[$e]:-${ENV_VAR_OF[$e]}}"
        fi
    done

    while IFS='|' read -r name targets desc opts; do
        [[ -z "$name" ]] && continue
        count=$((count + 1))
        [[ "$name" =~ ^[a-z0-9][a-z0-9_-]*$ ]] || bad "$(t err_bad_name "$name")"
        [[ "$seen" == *"|$name|"* ]] && bad "$(t chk_dup "$name")"
        seen+="$name|"
        IFS=',' read -ra list <<< "${targets//[[:space:]]/}"
        [[ ${#list[@]} -gt 0 ]] || bad "$(t chk_target "$name" "")"
        for target in "${list[@]}"; do
            [[ "$target" =~ ^([a-zA-Z0-9.-]*(\{domain\})?)(/[A-Za-z0-9._~/-]*[A-Za-z0-9._~-])?$ && -n "$target" ]] \
                || bad "$(t chk_target "$name" "$target")"
        done
        IFS=';' read -ra list <<< "$opts"
        for item in "${list[@]}"; do
            item="${item//[[:space:]]/}"
            [[ -z "$item" || "$item" =~ ^(group=[a-z0-9_-]+|grace=(yes|no)|varnish=(yes|no)|envs=[a-z0-9_,]+)$ ]] \
                || bad "$(t chk_option "$name" "$item")"
        done
    done <<< "$(load_apps)"
    if [[ $count -gt 0 ]]; then ok "$(t chk_apps "$count")"; else bad "$(t err_no_apps "$TM_APPS_CONF")"; fi

    if [[ -d "$TM_TRAEFIK_CONFIG_DIR" && -w "$TM_TRAEFIK_CONFIG_DIR" ]]; then
        ok "$TM_TRAEFIK_CONFIG_DIR"
    else
        bad "$(t err_config_dir "$TM_TRAEFIK_CONFIG_DIR")"
    fi
    if [[ -n "$TM_FILE_GROUP" ]] && ! getent group "$TM_FILE_GROUP" >/dev/null; then bad "$(t chk_group "$TM_FILE_GROUP")"; fi

    # Static configuration of Traefik: without these settings, the sites would
    # see the address of the relay instead of the visitor's during a warning.
    if [[ -z "$TM_TRAEFIK_STATIC_FILE" ]]; then
        note "$(t chk_static_unknown "$TM_RELAY_IP")"
    elif [[ ! -r "$TM_TRAEFIK_STATIC_FILE" ]]; then
        bad "$(t chk_static_missing "$TM_TRAEFIK_STATIC_FILE")"
    else
        static_has() { grep -vE '^[[:space:]]*#' "$TM_TRAEFIK_STATIC_FILE" | grep -qE -- "$1"; }
        if static_has "(^|[^0-9.])${TM_RELAY_IP//./\\.}(/32)?([^0-9.]|$)"; then ok "trustedIPs: $TM_RELAY_IP"; else bad "$(t chk_trusted "$TM_RELAY_IP")"; fi
        if static_has 'notAppendXForwardedFor"?[:=[:space:]]+"?true'; then ok "notAppendXForwardedFor"; else note "$(t chk_append)"; fi
        if static_has 'maintenance-auto@file'; then
            if [[ "$TM_AUTO_PAGE" == "yes" ]]; then ok "maintenance-auto@file"; else bad "$(t chk_auto_missing)"; fi
        elif [[ "$TM_AUTO_PAGE" == "yes" ]]; then
            note "$(t chk_auto_unused)"
        fi
    fi

    if ! docker info >/dev/null 2>&1; then
        bad "$(t chk_docker)"
    elif ! docker network inspect "$TM_DOCKER_NETWORK" >/dev/null 2>&1; then
        bad "$(t chk_network "$TM_DOCKER_NETWORK")"
    else
        ok "docker, $TM_DOCKER_NETWORK"
    fi
    [[ -z "$quiet" ]] && printf '\n%s\n\n' "$(t chk_summary "$errors")"
    [[ $errors -eq 0 ]]
}

cmd_detect() {
    local out="$TM_ROOT/apps.conf.detected"
    local -a args=(--envs "$TM_ENVS_CONF")
    command -v python3 >/dev/null || die "$(t err_python)"
    if [[ "${1:-}" == "--api" ]]; then
        args+=(--url "${2:-$TM_TRAEFIK_API_URL}")
    else
        args+=(--dir "$TM_TRAEFIK_CONFIG_DIR")
    fi
    [[ "$TM_WWW_ALIAS" == "yes" ]] && args+=(--www)
    python3 -I "$TM_ROOT/lib/detect_apps.py" "${args[@]}" | write_file "$out" || die "$(t detect_failed)"
    grep -vE '^#|^$' "$out"
    log_ok "$(t detect_done "$out")"
}

cmd_logs() {
    case "${1:-}" in
        relay) docker logs --tail 50 "$TM_RELAY_CONTAINER" ;;
        page)  docker logs --tail 50 "$TM_PAGE_CONTAINER" ;;
        auto)  need_env; cat "$TM_LOG_DIR/auto-${ENV_NAME}.log" ;;
        *)     die "$(t usage_logs)" ;;
    esac
}

# =============================================================================
# MAIN
# =============================================================================
COMMAND=""
ARGS=()
need_value() { [[ $# -ge 2 && -n "$2" ]] || die "$(t err_value "$1")"; }
while [[ $# -gt 0 ]]; do
    case "$1" in
        -e|--env)
            need_value "$@"
            if ! env_exists "$2"; then
                log_error "$(t err_bad_env "$2")"
                list_environments >&2
                exit 1
            fi
            ENV_NAME="$2"; shift 2 ;;
        --return)     need_value "$@"; OPT_RETURN="$2"; shift 2 ;;
        --message)    need_value "$@"; OPT_MESSAGE="$2"; shift 2 ;;
        --ip)         need_value "$@"; OPT_IPS="$2"; shift 2 ;;
        -h|--help)    COMMAND="help"; shift ;;
        -V|--version) COMMAND="version"; shift ;;
        *) if [[ -z "$COMMAND" ]]; then COMMAND="$1"; else ARGS+=("$1"); fi; shift ;;
    esac
done
read_options

case "$COMMAND" in
    warning-on|warning-off|maintenance-on|maintenance-off|all-off|auto|auto-bg|status|test)
        need_env
        "cmd_${COMMAND//-/_}" "${ARGS[@]}" ;;
    emergency-on|urgence-on)   need_env; cmd_emergency_on "${ARGS[0]:-}" ;;
    emergency-off|urgence-off) cmd_emergency_off ;;
    generate) cmd_generate ;;
    reload)   cmd_reload ;;
    check)    cmd_check ;;
    detect)   cmd_detect "${ARGS[@]}" ;;
    logs)     cmd_logs "${ARGS[0]:-}" ;;
    varnish-restart)
        [[ "$TM_VARNISH_ENABLED" == "yes" ]] || die "$(t varnish_disabled)"
        restart_varnish || die "$(t varnish_failed)" ;;
    version)  echo "traefik-site-maintenance $TM_VERSION" ;;
    ""|help)  tm_help ;;
    *) log_error "$(t err_unknown_command "$COMMAND")"; tm_help >&2; exit 1 ;;
esac

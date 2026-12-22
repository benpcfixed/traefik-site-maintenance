#!/bin/bash
# shellcheck disable=SC2034
# traefik-site-maintenance - English texts. WEB[]: seen by the visitors (HTML
# entities allowed). MSG[]: command line (printf formats).

WEB[DATE_FORMAT]="%Y-%m-%d %H:%M"
WEB[BANNER]="Maintenance planned at"
WEB[IN]="in"
WEB[CLOSE]="Hide the banner"
WEB[POPUP_TITLE]="Scheduled maintenance"
WEB[POPUP_TEXT]="This site will be unavailable from"
WEB[POPUP_ADVICE]="Please save your work and sign in again later."
WEB[BUTTON]="I understand"
WEB[APPS]="Affected:"
WEB[RETURN]="Expected return:"
WEB[TITLE]="Maintenance in progress"
WEB[TEXT]="This site is temporarily unavailable while we carry out maintenance. It will be back soon."
WEB[AUTO_TITLE]="Service temporarily unavailable"
WEB[AUTO_TEXT]="This site is not responding at the moment. Please try again in a few minutes."
WEB[REFRESH]="This page refreshes automatically every minute."
WEB[SUPPORT]="In an emergency, contact support:"

MSG[yes_no]="[y/N]"
MSG[err_no_envs]="No environment defined in %s"
MSG[err_env_required]="Several environments are defined: use -e <env>"
MSG[err_bad_env]="Unknown environment: %s"
MSG[err_write]="Cannot write %s"
MSG[err_not_generated]="Nothing generated yet: run \"maintenance.sh reload\" first"
MSG[err_container]="Container %s does not answer (docker logs)"
MSG[err_unknown_app]="Unknown application '%s' in environment '%s'"
MSG[err_bad_time]="Invalid time '%s': minutes (15) or time of day (22:30)"
MSG[err_bad_ip]="Invalid address: %s"
MSG[err_value]="Missing value after %s"
MSG[err_no_apps]="No application defined in %s"
MSG[err_bad_name]="Invalid name '%s' (lowercase letters, digits, - and _)"
MSG[err_config_dir]="Traefik directory missing or not writable: %s"
MSG[err_check]="Invalid configuration: nothing was changed"
MSG[err_compose]="docker compose failed"
MSG[err_not_applied]="Traefik does not apply the change on '%s' (expected: %s, answer: %s)"
MSG[err_unknown_command]="Unknown command: %s"
MSG[err_unknown_option]="Unknown option: %s"
MSG[err_python]="python3 is required by detect"
MSG[starting_container]="Starting %s"
MSG[stopped]="stopped"
MSG[title_generate]="Generation"
MSG[title_warning]="Warning - %s"
MSG[title_final]="Maintenance - %s"
MSG[title_emergency]="Emergency"
MSG[title_auto]="Warning, then maintenance at %2\$s - %1\$s"
MSG[title_all_off]="Back to normal - %s"
MSG[title_status]="Status - %s"
MSG[title_test]="Answer of each site through Traefik"
MSG[title_check]="Configuration check"
MSG[generated]="Files generated, current state kept"
MSG[reload_done]="Containers restarted"
MSG[stale_file]="Application no longer in apps.conf, file deleted: %s"
MSG[already_final]="%s: already in maintenance"
MSG[already_warning]="%s: warning already running until %s, countdown kept"
MSG[warning_on]="%s: warning displayed, maintenance announced at %s"
MSG[warning_off]="%s: warning lifted"
MSG[warning_only]="Announcement only: run maintenance-on yourself, or use auto"
MSG[final_on]="%s: maintenance page"
MSG[final_off]="%s: site reopened"
MSG[all_off_done]="Everything is back to normal - %s"
MSG[grace_info]="Grace period: %s min before switching %s"
MSG[countdown_warning]="Maintenance in %02d:%02d (Ctrl+C: stop here, the warning remains)"
MSG[countdown_grace]="Grace period: %02d:%02d"
MSG[cancelled_meanwhile]="The state was changed in the meantime: nothing more to do"
MSG[emergency_on_all]="Everything behind this Traefik is closed"
MSG[emergency_active]="EMERGENCY: everything is closed (emergency-off to reopen)"
MSG[emergency_still]="Emergency still active: everything remains closed (emergency-off to reopen)"
MSG[emergency_off]="Emergency lifted"
MSG[emergency_check]="Emergency files written, but the result is not confirmed: check at once"
MSG[closed]="%s: closed, checked"
MSG[bg_started]="Started in the background, log: %s"
MSG[bg_cancel]="Cancel: %s -e %s all-off"
MSG[pending]="Grace period until %2\$s: %1\$s"
MSG[status_until]="until %s"
MSG[status_return]="expected return %s"
MSG[varnish_restart]="Restarting %s"
MSG[varnish_ok]="Varnish is stable"
MSG[varnish_failed]="Varnish did not restart properly"
MSG[varnish_abort]="Varnish is not stable: the maintenance is NOT lifted"
MSG[varnish_disabled]="Varnish is disabled (TM_VARNISH_ENABLED)"
MSG[chk_value]="%s: invalid value '%s'"
MSG[chk_digest]="TM_NGINX_IMAGE is not pinned by digest (@sha256:...)"
MSG[chk_env]="envs.conf: invalid line '%s' (a domain or a variable is required)"
MSG[chk_dup]="apps.conf: '%s' defined twice"
MSG[chk_target]="apps.conf, %s: invalid target '%s'"
MSG[chk_option]="apps.conf, %s: invalid option '%s'"
MSG[chk_apps]="%s application(s)"
MSG[chk_group]="Unknown group: %s"
MSG[chk_static_unknown]="TM_TRAEFIK_STATIC_FILE is empty: check by hand that Traefik trusts %s (see README)"
MSG[chk_static_missing]="Cannot read %s"
MSG[chk_trusted]="Traefik does not trust the relay: add %s/32 to forwardedHeaders.trustedIPs"
MSG[chk_append]="During a warning, the address of the relay is added at the end of X-Forwarded-For. Traefik behind a proxy (tunnel, CDN): set notAppendXForwardedFor: true. Traefik exposed directly: do NOT set it (README)"
MSG[chk_auto_missing]="Traefik uses maintenance-auto@file but TM_AUTO_PAGE is \"no\": every site would be down"
MSG[chk_auto_unused]="TM_AUTO_PAGE: add maintenance-auto@file to the entry point middlewares, after reload"
MSG[chk_docker]="Docker does not answer"
MSG[chk_network]="Docker network not found: %s"
MSG[chk_summary]="%s error(s)"
MSG[detect_failed]="Detection failed"
MSG[detect_done]="Proposal written to %s: review it, then copy it to apps.conf"
MSG[usage_logs]="Usage: logs relay|page|auto"
MSG[cancelled]="Cancelled"

MSG[inst_title]="Installation"
MSG[inst_need_docker]="docker and docker compose are required"
MSG[inst_need_root]="--group requires root"
MSG[inst_ask_target]="Installation directory"
MSG[inst_ask_config_dir]="Traefik dynamic directory (file provider)"
MSG[inst_ask_network]="Docker network shared with Traefik"
MSG[inst_ask_relay_ip]="Free fixed address on this network, for the relay"
MSG[inst_ask_relay_url]="Address of Traefik on this network"
MSG[inst_bad_example]="Unknown example: %s"
MSG[inst_confirm]="Install in %s?"
MSG[inst_kept]="%s kept"
MSG[inst_created]="%s created"
MSG[inst_done]="Installed in %s"
MSG[unin_title]="Uninstallation"
MSG[unin_confirm]="Reopen the sites and remove the containers and the generated files?"
MSG[unin_auto]="Traefik still uses maintenance-auto@file (%s). Remove it and restart Traefik first, otherwise every site would be down. --force to ignore."
MSG[unin_auto_unknown]="TM_AUTO_PAGE is active: remove maintenance-auto@file from Traefik and restart it first, then use --force."
MSG[unin_removed]="Removed: %s"
MSG[unin_failed]="Failed: %s"
MSG[unin_done]="Uninstalled. Remove %s from forwardedHeaders.trustedIPs of Traefik."

tm_help() {
    cat << HELPEOF
traefik-site-maintenance $TM_VERSION

  ./maintenance.sh [-e <env>] <command> [app] [options]

  Without [app], or with "all": every application of the environment.
  WHEN: minutes (15) or time of day (22:30). Default: ${TM_WARNING_MINUTES} min.

  auto [app] [WHEN]         Warning with countdown, then maintenance
  auto-bg [app] [WHEN]      Same in the background
  warning-on [app] [WHEN]   Warning only
  warning-off [app]
  maintenance-on [app]      Maintenance page
  maintenance-off [app]
  all-off                   Back to normal

  emergency-on [app]        Closes at once, for everybody, without warning.
                            Without [app]: everything behind this Traefik
  emergency-off

  status | test             State, and real answer of each site
  check | reload            After any change of configuration
  generate                  Like reload, containers untouched
  detect [--api [URL]]      Proposes apps.conf from the Traefik routes
  logs relay|page|auto
  varnish-restart | version | help

OPTIONS
  --return WHEN             Expected return, shown to the visitors
  --message "TEXT"          Free text, shown to the visitors
  --ip ADDRESS[,ADDRESS]    Addresses that keep access (default: TM_BYPASS_IPS)

ENVIRONMENTS
$(list_environments)
HELPEOF
}

tm_install_help() {
    cat << HELPEOF
sudo ./install.sh [options]        (asks for what is missing)

  --lang en|fr           --target DIR           --traefik-config-dir DIR
  --network NAME         --relay-ip ADDRESS     --relay-url URL
  --example NAME         single-env, multi-env or path-prefix
  --group NAME           shared admin group     --user NAME (repeatable)
  --yes                  no question, default values
HELPEOF
}

tm_uninstall_help() {
    cat << HELPEOF
sudo ./uninstall.sh [options]

  --purge     also delete this directory, the logs and the group created
  --yes       no question
  --force     continue even if Traefik still uses maintenance-auto@file
HELPEOF
}

tm_next_steps() { # $1=directory
    cat << HELPEOF

  1. Traefik static configuration (see README): trust the relay address,
     then restart Traefik.
  2. cd $1
  3. Edit maintenance.conf and envs.conf
  4. ./maintenance.sh detect, then cp apps.conf.detected apps.conf
  5. ./maintenance.sh check && ./maintenance.sh reload && ./maintenance.sh test
HELPEOF
}

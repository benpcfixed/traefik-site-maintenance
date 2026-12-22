# traefik-site-maintenance 1.0.0

*Version française : [README.fr.md](README.fr.md)*

Maintenance switch for the sites published by Traefik. One command to:

- **warn**: banner and popup with a live countdown, the site keeps working;
- **put into maintenance**: a page (503) replaces the site, your addresses keep access;
- **close in an emergency**: everything behind Traefik, for everybody, within 2 seconds;
- **never stay silent**: automatic page when a site stops answering (502, 504).

The existing Traefik routes are not modified: the tool adds and removes its own routing
files, with a higher priority. The state is held by these files, so it survives a restart of
Traefik and of the server.

## Why this tool

Maintenance plugins for Traefik usually replace the site with a 503 page, without notice. Here,
**visitors are warned before the interruption**, and nothing runs inside Traefik.

- **Warn, then close**: the site keeps working under a live countdown, then maintenance
  starts by itself at the announced time (`auto`).
- **Works with hardened sites**: banner, popup and countdown without JavaScript, without
  changing the site or loosening its CSP.
- **No code inside Traefik**: no third-party plugin, no admin page to protect, no published
  port, no access to the Docker socket.
- **Routes left alone**: no middleware or label to add site by site. The original
  authentication and TLS still apply during the warning.
- **Precise scope**: one site, a group, a path prefix, an environment or everything.
- **Designed for APIs**: 503 answer in JSON with `Retry-After`, and delayed closing so that
  work in progress can be saved.
- **Verified result**: every command checks its effect through Traefik before reporting
  success.
- **Tested for real**: every command behind a real Traefik, the display in Chromium, Firefox
  and WebKit.

Another tool is a better fit if you need a web interface, recurring time slots or country
filtering: this one is driven from the command line.

## How it works

```
normal       visitor --> Traefik --> site
warning      visitor --> Traefik --> relay (adds the banner) --> Traefik --> site
maintenance  visitor --> Traefik --> page
```

- The **relay** sends the request back to Traefik, which applies the original route:
  authentication, headers and TLS to the site are kept. There is no backend to declare.
- Banner, popup and countdown are HTML and CSS, **without JavaScript**: they work with a
  strict security policy (CSP), as long as it allows the site's own style sheets
  (`style-src 'self'`). The time is the server's.

## Requirements

- Traefik 3.7 or later, with a *file* provider on a **directory**
  (`providers.file.directory`, `watch: true`).
- Docker with Compose v2, bash 4.3+, python3 (for `detect`), on the same host.
- A Docker network shared with Traefik, with a defined subnet (fixed addresses).

## Installation

```bash
sudo ./install.sh          # asks questions; ./install.sh --help to use options instead
cd /opt/traefik-site-maintenance
```

**1. Traefik trusts the relay.** In its static configuration, for each entry point of the
sites (`172.20.0.253` = `TM_RELAY_IP`):

```yaml
entryPoints:
  websecure:
    address: ":443"
    forwardedHeaders:
      trustedIPs: ["172.20.0.253/32"]     # add to the existing addresses
      notAppendXForwardedFor: true        # ONLY if Traefik is behind a proxy
```

> `notAppendXForwardedFor` prevents the relay's address from being added to
> `X-Forwarded-For`. Only set it if a proxy in front of Traefik (tunnel, CDN, load
> balancer) already fills this header. If Traefik is exposed directly, the sites would no
> longer receive the visitors' addresses.

Restart Traefik.

**2. Configuration.** Edit `maintenance.conf` (every setting is explained there) and
`envs.conf`, then let the tool propose the list of sites:

```bash
./maintenance.sh detect                 # reads the routes; --api to query the API
cp apps.conf.detected apps.conf         # after review
./maintenance.sh check                  # checks everything, changes nothing
./maintenance.sh reload                 # creates the containers and the files
./maintenance.sh test                   # every site answers
```

**3. Automatic page (optional).** Set `TM_AUTO_PAGE="yes"`, run `reload`, **and only then**
add the middleware to the entry point and restart Traefik:

```yaml
    http:
      middlewares:
        - maintenance-auto@file
```

> An entry point that refers to a missing middleware takes **every** site down (404).
> Remove this line before uninstalling. `check` and `uninstall.sh` verify it.

## Usage

| Command | Effect |
|---|---|
| `auto [site] [WHEN]` | warning with countdown, then maintenance |
| `auto-bg [site] [WHEN]` | same in the background |
| `warning-on` / `warning-off [site]` | warning only |
| `maintenance-on` / `maintenance-off [site]` | maintenance page |
| `all-off` | back to normal (except an emergency) |
| `emergency-on [site]` / `emergency-off` | closes at once, without exception |
| `status`, `test` | state, real answer of each site |
| `check`, `reload` | after any change of configuration |
| `logs relay\|page\|auto` | logs |

Without `site`, the command applies to every site. `WHEN` is a number of minutes (`15`) or
a time of day (`22:30`). With several environments, add `-e name`.

```bash
# Update tonight: warn from now on, close at 22:30, back around 23:00
./maintenance.sh auto-bg shop 22:30 --return 23:00 --message "Moving to version 2"
./maintenance.sh maintenance-off shop

# Vulnerability found: close everything, then reopen
./maintenance.sh emergency-on
./maintenance.sh emergency-off
```

`auto-bg` does not survive a restart of the server: the warning stays, but the maintenance
does not start. Check with `status`.

### Who keeps access during a maintenance

The addresses in `TM_BYPASS_IPS` (or `--ip`) see the normal site, to check an update before
reopening. Nobody does during an emergency.

Behind a proxy, the address comes from a header (`TM_CLIENT_IP_HEADER`, for example
`Cf-Connecting-Ip`). **Only set it if that proxy is the only way in**, otherwise anybody can
forge the header.

### Sites

`apps.conf`, one line per site: `name|target(s)|description|options`.

```
shop|shop.{domain}|Shop|group=shop
api|api.{domain}|Shop API|group=shop;grace=yes
intranet|{domain}/Intranet|Intranet|
```

- `group`: the sites of a group switch together.
- `grace=yes`: closes `TM_GRACE_MINUTES` after the others, so that work in progress is saved.
- `envs=a,b`: only in these environments. `varnish=yes`: cache restarted before reopening.

Complete examples are in `examples/`.

### Appearance

Name, logo, colors and contact are set in `maintenance.conf`, texts in `lang/en.sh`.
Templates are in `templates/`. Then run `reload`.

## Security

- Unprivileged nginx containers (user 101, no capability, read-only file system, limited
  memory), no published port, no access to the Docker socket.
- Official nginx image pinned by digest. To update: change `TM_NGINX_IMAGE`, then `reload`.
- The relay only accepts Traefik when `TM_TRAEFIK_IP` is set.
- Configuration files are parsed, never executed. Messages and descriptions are escaped in
  the pages.
- The warning is not a protection: a knowledgeable visitor can avoid it. Maintenance and
  emergency cannot be bypassed with a browser header (unless `TM_CLIENT_IP_HEADER` is
  misused, see above).
- Only sites behind Traefik are covered, not a service published beside it.

## Limits

- Traefik stopped: no page can be displayed.
- The countdown stops at zero without reloading the page: work in progress is not lost.
- The banner is added to HTML pages containing `</body>`. APIs and files are not modified.
- Browser too old for the countdown: the start time is still displayed.
- Closing an authentication service also closes the sites that depend on it.

## Uninstallation

```bash
sudo ./uninstall.sh            # reopens the sites, keeps the configuration
sudo ./uninstall.sh --purge    # also deletes the configuration and the logs
```

Then remove the relay's address from `trustedIPs`.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Every site in 404 | `maintenance-auto@file` used by Traefik but missing: `reload`, or remove the line |
| `check`: relay not trusted | address missing from `trustedIPs`, or Traefik not restarted |
| Warning active, no banner | page without `</body>`, or CSP without `style-src 'self'` |
| 502 during a warning | wrong `TM_RELAY_URL`, or certificate refused (`TM_RELAY_TLS_VERIFY`) |
| You are blocked despite `TM_BYPASS_IPS` | `TM_CLIENT_IP_HEADER` to set, or IPv6 address |

## Tests

```bash
sudo tests/run.sh --coverage   # every command behind a real Traefik, 100 % of the lines
sudo tests/browsers.sh         # Chromium, Firefox and WebKit (Safari's engine)
```

The tests create their own containers. Do not run them on a server where the tool is installed.

## License

Free software, [MIT](LICENSE) license.

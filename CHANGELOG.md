# Changelog

## 1.0.1

- `auto` and `status`: the title of the automatic switch and the grace period line were cut short,
  with a `printf` error. They are complete again, in French and in English.
- No more `Broken pipe` messages where SIGPIPE is ignored (CI runners, some services).

## 1.0.0

First version.

- Warning (banner, popup, live countdown without JavaScript), maintenance page, emergency
  closing, automatic page for 502 and 504.
- Sites by host name or by path prefix, groups, grace period, several environments.
- `check`, `status`, `test`, `detect`; every switch is verified through Traefik.
- French and English.

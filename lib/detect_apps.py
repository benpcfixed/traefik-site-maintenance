#!/usr/bin/env python3
"""traefik-site-maintenance - proposes an apps.conf from the Traefik routes.

Source: the files of the dynamic directory (default) or the Traefik API.
Standard library only. The proposal is printed on stdout.
"""

import argparse
import base64
import json
import os
import pathlib
import re
import sys
import urllib.error
import urllib.request

RULE = re.compile(r"""^(?!\s*\#)(?:.*[\s{,])?["']?rule["']?\s*[:=]\s*(.+?)\s*$""", re.IGNORECASE)
ENV_CALL = re.compile(r"""\{\{\s*env\s+["'](\w+)["']\s*\}\}""")


def load_envs(path):
    envs = []
    for line in pathlib.Path(path).read_text(encoding="utf-8").splitlines():
        if "|" not in line or line.lstrip().startswith("#"):
            continue
        parts = [p.strip() for p in line.split("|")] + ["", "", ""]
        envs.append({"name": parts[0], "domain": parts[2].lower(), "var": parts[3]})
    if not envs:
        raise ValueError(f"{path}: no environment")
    return envs


def rules_from_dir(directory):
    rules = []
    for path in sorted(pathlib.Path(directory).rglob("*")):
        if path.suffix not in (".yml", ".yaml", ".toml") or path.name.startswith("maintenance-"):
            continue
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            found = RULE.match(line)
            if found:
                # Quotes escaped in a double-quoted YAML string, for {{env "X"}}.
                rules.append(found.group(1).replace('\\"', '"'))
    return rules


def rules_from_api(url, auth):
    rules, page = [], 1
    while page:
        request = urllib.request.Request(
            f"{url.rstrip('/')}/api/http/routers?per_page=200&page={page}"
        )
        if auth:
            token = base64.b64encode(auth.encode()).decode()
            request.add_header("Authorization", f"Basic {token}")
        with urllib.request.urlopen(request, timeout=15) as response:
            data = json.load(response)
            following = int(response.headers.get("X-Next-Page") or 1)
        rules += [
            r.get("rule", "")
            for r in data
            if r.get("provider") != "internal" and not r.get("name", "").startswith("maintenance-")
        ]
        page = following if following > page else 0
    return rules


def arguments(rule, matcher):
    values = []
    for block in re.findall(rf"(?<!!)\b{matcher}\(([^)]*)\)", rule):
        values += re.findall(r"`([^`]+)`", block)
    return values


def hosts_and_paths(rules, envs, www):
    """{host: {paths}}; an empty path set element means "the whole host"."""
    by_var = {e["var"]: e["domain"] for e in envs if e["var"]}
    sites = {}
    for rule in rules:
        rule = ENV_CALL.sub(lambda m: by_var.get(m.group(1), ""), rule)
        paths = {p.rstrip("/") for p in arguments(rule, "PathPrefix")}
        for host in arguments(rule, "Host"):
            host = host.lower()
            if www and host.startswith("www."):
                host = host[4:]
            sites.setdefault(host, set()).update(paths or {""})
    return sites


def generic(host, envs):
    """csp.example.com -> ("csp.{domain}", env); a foreign host is kept as is."""
    for env in sorted(envs, key=lambda e: -len(e["domain"])):
        if env["domain"] and (host == env["domain"] or host.endswith("." + env["domain"])):
            return host[: len(host) - len(env["domain"])] + "{domain}", env["name"]
    return host, None


def proposal(sites, envs):
    found = {}
    for host, paths in sorted(sites.items()):
        target, env = generic(host, envs)
        # A route on the whole host wins over the routes on some of its paths.
        for path in [""] if "" in paths else sorted(paths):
            found.setdefault(target + path, set()).add(env)
    names, apps = set(), []
    for target, present in found.items():
        host, _, path = target.partition("/")
        base = path or host.replace("{domain}", "").strip(".") or "site"
        name = re.sub(r"[^a-z0-9_-]+", "-", base.lower()).strip("-_") or "site"
        unique, n = name, 2
        while unique in names:
            unique, n = f"{name}-{n}", n + 1
        names.add(unique)
        apps.append((unique, target, base, present))
    lines = []
    for name, target, label, present in apps:
        options = []
        if name.endswith("api") and name[:-3] in names:
            options += [f"group={name[:-3]}", "grace=yes"]
        elif name + "api" in names:
            options.append(f"group={name}")
        if None not in present and len(present) < len(envs):
            options.append("envs=" + ",".join(e["name"] for e in envs if e["name"] in present))
        lines.append(f"{name}|{target}|{label}|{';'.join(options)}")
    return lines


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--envs", required=True)
    parser.add_argument("--dir")
    parser.add_argument("--url")
    parser.add_argument("--www", action="store_true")
    args = parser.parse_args(argv)
    try:
        envs = load_envs(args.envs)
        if args.url:
            rules = rules_from_api(args.url, os.environ.get("TM_TRAEFIK_API_AUTH", ""))
        else:
            rules = rules_from_dir(args.dir)
    except (OSError, ValueError) as exc:
        sys.stderr.write(f"error: {exc}\n")
        return 2
    lines = proposal(hosts_and_paths(rules, envs, args.www), envs)
    if not lines:
        sys.stderr.write("error: no route with a Host found\n")
        return 1
    print("# Proposal of \"maintenance.sh detect\": REVIEW IT, then copy it to apps.conf.")
    print("# name|target(s)|description|options")
    print("# The description is shown to the visitors.\n")
    print("\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())

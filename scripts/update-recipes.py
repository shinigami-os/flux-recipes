#!/usr/bin/env python3
# usage: update-recipes.py report [--json] | apply <recipe> | cacheable <recipe>... | missing
# Looks at every recipe pinned to a GitHub tag or release and compares it with upstream. `apply` rewrites one recipe
# (version, url, sha256) and prints what it did as JSON; the workflow builds it and opens the pull request. `missing` lists
# the cacheable recipes whose archive, under the name a machine would look for, is not in the package cache.
import hashlib
import io
import json
import os
import re
import subprocess
import sys
import tarfile
import tomllib
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CACHE_INDEX = "https://dl.kira-linux.com/cache/meta/index.json"
PRERELEASE = re.compile(r"(?i)(^|[^a-z])(rc|beta|alpha|dev|pre|nightly|snapshot)([^a-z]|$)")
GIT_URL = re.compile(r"^git\+https://github\.com/([^/]+/[^#]+?)(?:\.git)?#(.+)$")
DOWNLOAD_URL = re.compile(r"^https://github\.com/([^/]+/[^/]+)/releases/download/(.+)/[^/]+$")
RAW_URL = re.compile(r"^https://github\.com/([^/]+/[^/]+)/raw/([^/]+)/")
ARCHIVE_URL = re.compile(r"^https://github\.com/([^/]+/[^/]+)/archive/refs/tags/(.+?)\.(?:tar\.gz|zip)$")


def field(text, key):
    match = re.search(rf"^{key}[ \t]*=[ \t]*(.*)$", text, re.M)
    return match[1].strip().strip('"') if match else ""


def numbers(tag):
    found = re.findall(r"\d+(?:\.\d+)+", urllib.parse.unquote(tag))
    return tuple(int(n) for n in found[-1].split(".")) if found else None


def dotted(tag):
    return ".".join(map(str, numbers(tag)))


def api(path):
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "kira-recipe-updater"}
    if os.environ.get("GITHUB_TOKEN"):
        headers["Authorization"] = "Bearer " + os.environ["GITHUB_TOKEN"]
    try:
        with urllib.request.urlopen(urllib.request.Request("https://api.github.com" + path, headers=headers), timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        if error.code == 403:
            sys.exit("GitHub API rate limit reached: set GITHUB_TOKEN")
        raise


def latest_tag(repo, pattern):
    accept = re.compile(pattern) if pattern else None
    usable = lambda tag: numbers(tag) and not PRERELEASE.search(tag) and (not accept or accept.search(tag))
    releases = [r["tag_name"] for r in api(f"/repos/{repo}/releases?per_page=50") if not r["prerelease"] and not r["draft"]]
    tags = [t for t in releases if usable(t)]
    if not tags:
        tags = [t["name"] for t in api(f"/repos/{repo}/tags?per_page=100") if usable(t["name"])]
    return max(tags, key=numbers) if tags else None


def load(name):
    text = (ROOT / name / "kotodama").read_text()
    url, sha = field(text, "url"), field(text, "sha256")
    if not url or (url.startswith("git+") and not sha):
        return None
    for kind, pattern in (("git", GIT_URL), ("file", DOWNLOAD_URL), ("file", RAW_URL), ("file", ARCHIVE_URL)):
        match = pattern.match(url)
        if match:
            return {"name": name, "text": text, "kind": kind, "url": url, "repo": match[1], "tag": urllib.parse.unquote(match[2])}
    return None


def inspect(name, config):
    if name in config.get("skip", {}):
        return None
    recipe = load(name)
    if not recipe:
        return None
    latest = latest_tag(recipe["repo"], config.get("tags", {}).get(name))
    current, newest = numbers(recipe["tag"]), numbers(latest or "")
    if not (current and newest):
        status = "needs a rule"
    elif name in config.get("hold", {}):
        status = "held" if newest > current else "current"
    else:
        status = "outdated" if newest > current else "current"
    return {"name": name, "repo": recipe["repo"], "current": recipe["tag"], "latest": latest, "status": status,
            "reason": config.get("hold", {}).get(name, "")}


def everything():
    config = tomllib.loads((ROOT / "updates.toml").read_text())
    names = sorted(p.parent.name for p in ROOT.glob("*/kotodama"))
    return [row for row in (inspect(n, config) for n in names) if row]


def report(as_json):
    rows = everything()
    if as_json:
        print(json.dumps(rows))
        return
    order = {"outdated": 0, "held": 1, "needs a rule": 2, "current": 3}
    lines = ["| status | recipe | now | upstream | note |", "|---|---|---|---|---|"]
    for r in sorted(rows, key=lambda r: (order[r["status"]], r["name"])):
        lines.append(f"| {r['status']} | {r['name']} | {r['current']} | {r['latest']} | {r['reason']} |")
    counts = {s: sum(r["status"] == s for r in rows) for s in order}
    lines.append("")
    lines.append(", ".join(f"{n} {s}" for s, n in counts.items()))
    text = "\n".join(lines)
    print(text)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        Path(os.environ["GITHUB_STEP_SUMMARY"]).write_text("## Recipe updates\n\n" + text + "\n")


def commit_of(repo, tag):
    out = subprocess.run(["git", "ls-remote", f"https://github.com/{repo}.git", f"refs/tags/{tag}", f"refs/tags/{tag}^{{}}"],
                         check=True, capture_output=True, text=True).stdout.split("\n")
    refs = {line.split("\t")[1]: line.split("\t")[0] for line in out if line}
    return refs.get(f"refs/tags/{tag}^{{}}") or refs[f"refs/tags/{tag}"]


def sha256_of(url):
    digest = hashlib.sha256()
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "kira-recipe-updater"}), timeout=60) as response:
        while chunk := response.read(1 << 20):
            digest.update(chunk)
    return digest.hexdigest()


def apply(name):
    config = tomllib.loads((ROOT / "updates.toml").read_text())
    row = inspect(name, config)
    if not row or row["status"] != "outdated":
        sys.exit(f"{name}: nothing to update ({row['status'] if row else 'not followed'})")
    recipe = load(name)
    old, new = recipe["tag"], row["latest"]
    old_dotted, new_dotted = dotted(old), dotted(new)
    if recipe["kind"] == "git":
        url = recipe["url"].rsplit("#", 1)[0] + "#" + new
        sha = commit_of(recipe["repo"], new)
    else:
        spelling = next(q for q in (lambda t: t, lambda t: urllib.parse.quote(t, safe="/"), lambda t: urllib.parse.quote(t, safe=""))
                        if q(old) in recipe["url"])
        url = recipe["url"].replace(spelling(old), spelling(new)).replace(old_dotted, new_dotted)
        sha = sha256_of(url)
    text = recipe["text"]
    text = re.sub(r"^url[ \t]*=.*$", lambda _: f"url = {url}", text, count=1, flags=re.M)
    text = re.sub(r"^sha256[ \t]*=.*$", lambda _: f"sha256 = {sha}", text, count=1, flags=re.M)
    text = re.sub(r"^version[ \t]*=.*$", lambda _: f"version = {new_dotted}", text, count=1, flags=re.M)
    (ROOT / name / "kotodama").write_text(text)
    leftover = old_dotted in text.split("[source]")[-1] if "[source]" in text else False
    print(json.dumps({"name": name, "repo": row["repo"], "old": old, "new": new, "version": new_dotted,
                      "old_version": field(recipe["text"], "version"), "leftover_old_version": leftover}))


def is_cacheable(name):
    # only a recipe with a pinned source is built once and kept in the cache: meta and rolling recipes never are
    recipe = ROOT / name / "kotodama"
    if not re.fullmatch(r"kira-[A-Za-z0-9+._-]+", name) or not recipe.is_file():
        return False
    text = recipe.read_text()
    return bool(field(text, "url") and field(text, "sha256"))


def cacheable(names):
    for name in names:
        if is_cacheable(name):
            print(name)


def alpine_versions(names):
    found = {}
    for repo in ("main", "community") if names else ():
        url = f"https://dl-cdn.alpinelinux.org/alpine/edge/{repo}/x86_64/APKINDEX.tar.gz"
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "kira-recipe-updater"}), timeout=60) as response:
            with tarfile.open(fileobj=io.BytesIO(response.read()), mode="r:gz") as archive:
                index = archive.extractfile("APKINDEX").read().decode()
        for block in index.split("\n\n"):
            entry = dict(line.split(":", 1) for line in block.splitlines() if line[1:2] == ":")
            if entry.get("P") in names and entry["P"] not in found:
                found[entry["P"]] = entry["V"]
    return found


def cache_key(name, text, alpine):
    # the same name flux_recipe_cache_key gives: sha256 of "cflags" or "cflags|pkg=ver ...", first 6 hex digits
    flags = re.search(r"^cflags[ \t]*=[ \t]*(.*?)[ \t]*$", text, re.M)
    flags = flags[1] if flags else ""
    stamp = " ".join(f"{dep}={alpine.get(dep, '')}" for dep in field(text, "rebuild_on").split())
    if stamp:
        flags += "|" + stamp
    return f"{name}_{field(text, 'version')}-{hashlib.sha256(flags.encode()).hexdigest()[:6]}.tar.zst"


def missing():
    with urllib.request.urlopen(urllib.request.Request(CACHE_INDEX, headers={"User-Agent": "kira-recipe-updater"}), timeout=60) as response:
        published = {entry["filename"] for entry in json.load(response)}
    names = [p.parent.name for p in sorted(ROOT.glob("*/kotodama")) if is_cacheable(p.parent.name)]
    texts = {name: (ROOT / name / "kotodama").read_text() for name in names}
    alpine = alpine_versions({dep for text in texts.values() for dep in field(text, "rebuild_on").split()})
    for name in names:
        archive = cache_key(name, texts[name], alpine)
        if archive not in published:
            print(f"{name} {archive}")


if __name__ == "__main__":
    args = sys.argv[1:]
    if args[:1] == ["report"]:
        report("--json" in args)
    elif args[:1] == ["cacheable"]:
        cacheable(args[1:])
    elif args == ["missing"]:
        missing()
    elif len(args) == 2 and args[0] == "apply":
        apply(args[1])
    else:
        sys.exit(__doc__)

"""Send GitHub the package lists of the apps under vendor/ (README, test T).

GitHub's dependency graph does not read files in a folder named vendor/, so it raises no alert for
them. This script reads the lists itself and sends them as one snapshot:
https://docs.github.com/en/rest/dependency-graph/dependency-submission

Python's standard library only: it runs with a token that may write to the repository, so it
installs nothing and runs nothing from the lists. A line that it cannot read as an exact version
stops it, because a package left out in silence would look like a package without flaws.

Usage: submit-dependencies.py            sends the snapshot (in the workflow)
       submit-dependencies.py --print    prints it and sends nothing
"""
import datetime
import json
import os
import pathlib
import re
import sys
import urllib.parse
import urllib.request

LISTS = [
    "vendor/toy-api/requirements.txt",
    "vendor/toy-worker/requirements.txt",
    "vendor/toy-frontend/package-lock.json",
]


def told(path):
    """The path GitHub is told: apps/ in place of vendor/.

    GitHub takes a list sent under vendor/ and raises no alert for it (README, test T). So the
    path in an alert is not the file's own: read vendor/ for apps/.
    """
    return "apps/" + path.removeprefix("vendor/")

PIN = re.compile(r"([A-Za-z0-9][A-Za-z0-9._-]*)(?:\[[A-Za-z0-9._,\s-]*\])?==([A-Za-z0-9][A-Za-z0-9.!+_-]*)")


def python_packages(text):
    found = {}
    for number, raw in enumerate(text.splitlines(), 1):
        line = re.sub(r"(^|\s)#.*", "", raw).strip()
        if not line:
            continue
        pin = PIN.fullmatch(line)
        if not pin:
            raise ValueError(f"line {number} is not an exact version")
        name = re.sub(r"[-_.]+", "-", pin[1]).lower()
        version = urllib.parse.quote(pin[2], safe="")
        found[f"{name}@{pin[2]}"] = {"package_url": f"pkg:pypi/{name}@{version}", "scope": "runtime"}
    return found


def npm_packages(text):
    lock = json.loads(text)
    if lock.get("lockfileVersion") not in (2, 3):
        raise ValueError("not a lock file of version 2 or 3")
    found = {}
    for place, entry in lock["packages"].items():
        if "node_modules/" not in place or entry.get("link"):
            continue  # the app itself, or a link to a folder of its own
        name = entry.get("name") or place.rpartition("node_modules/")[2]
        version = entry["version"]
        url = f"pkg:npm/{urllib.parse.quote(name, safe='/')}@{urllib.parse.quote(version, safe='')}"
        key = f"{name}@{version}"
        # The same version can stand in several places: it ships if one of them ships.
        ships = not entry.get("dev") or found.get(key, {}).get("scope") == "runtime"
        found[key] = {"package_url": url, "scope": "runtime" if ships else "development"}
    return found


def snapshot(root, env, now):
    manifests = {}
    for path in LISTS:
        text = (root / path).read_text(encoding="utf-8")
        read = npm_packages if path.endswith("package-lock.json") else python_packages
        try:
            packages = read(text)
        except (ValueError, KeyError) as fault:
            raise SystemExit(f"FAILED: {path}: {fault}")
        if not packages:
            raise SystemExit(f"FAILED: {path}: no package found")
        name = told(path)
        manifests[name] = {"name": name, "file": {"source_location": name}, "resolved": packages}
    server = f"{env['GITHUB_SERVER_URL']}/{env['GITHUB_REPOSITORY']}"
    return {
        "version": 0,
        "sha": env["GITHUB_SHA"],
        "ref": env["GITHUB_REF"],
        "job": {"id": env["GITHUB_RUN_ID"], "correlator": "submit-dependencies"},
        "detector": {"name": "submit-dependencies", "version": "1.0.0", "url": server},
        "scanned": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "manifests": manifests,
    }


def send(body, env):
    request = urllib.request.Request(
        f"{env['GITHUB_API_URL']}/repos/{env['GITHUB_REPOSITORY']}/dependency-graph/snapshots",
        data=json.dumps(body).encode(),
        method="POST",
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {env['GH_TOKEN']}",
            "Content-Type": "application/json",
            "X-GitHub-Api-Version": "2022-11-28",
        },
    )
    with urllib.request.urlopen(request, timeout=30) as answer:  # an HTTP error ends the job as failed
        return json.load(answer)


def main():
    env = os.environ
    body = snapshot(pathlib.Path("."), env, datetime.datetime.now(datetime.timezone.utc))
    if sys.argv[1:] == ["--print"]:
        print(json.dumps(body, indent=2))
        return
    answer = send(body, env)
    for name, manifest in body["manifests"].items():
        print(f"{name}: {len(manifest['resolved'])} packages sent")
    print(f"GitHub answered: {answer.get('result')}: {answer.get('message')}")
    if answer.get("result") not in ("SUCCESS", "ACCEPTED"):
        raise SystemExit("FAILED: GitHub did not take the list")


if __name__ == "__main__":
    main()

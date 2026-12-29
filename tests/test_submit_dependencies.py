"""The script that tells GitHub which packages the apps under vendor/ use (README, test T)."""
import datetime
import importlib.util
import json
import pathlib

import pytest

ROOT = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("submit", ROOT / ".github/scripts/submit-dependencies.py")
submit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(submit)

ENV = {
    "GITHUB_SERVER_URL": "https://github.com",
    "GITHUB_REPOSITORY": "someone/something",
    "GITHUB_SHA": "a" * 40,
    "GITHUB_REF": "refs/heads/main",
    "GITHUB_RUN_ID": "1",
}


def test_python_names_extras_and_comments():
    found = submit.python_packages("# a note\n\nuvicorn[standard]==0.27.0  # why\npdfminer.six==20260107\nPyYAML==6.0.3\n")
    assert [p["package_url"] for p in found.values()] == [
        "pkg:pypi/uvicorn@0.27.0", "pkg:pypi/pdfminer-six@20260107", "pkg:pypi/pyyaml@6.0.3"]


@pytest.mark.parametrize("line", ["fastapi", "fastapi>=0.1", "fastapi==0.*", "-r other.txt", "a==1 b==2"])
def test_a_line_without_an_exact_version_stops(line):
    with pytest.raises(ValueError):
        submit.python_packages(f"certifi==2026.10.18\n{line}\n")


def test_npm_scopes_nesting_and_development():
    lock = {"lockfileVersion": 3, "packages": {
        "": {"name": "app", "version": "1.0.0"},
        "node_modules/@babel/core": {"version": "7.0.0", "dev": True},
        "node_modules/a/node_modules/b": {"version": "2.0.0"},
        "node_modules/c/node_modules/b": {"version": "2.0.0", "dev": True},
        "node_modules/own": {"link": True, "resolved": "own"}}}
    found = submit.npm_packages(json.dumps(lock))
    assert {p["package_url"]: p["scope"] for p in found.values()} == {
        "pkg:npm/%40babel/core@7.0.0": "development", "pkg:npm/b@2.0.0": "runtime"}


def test_an_old_npm_lock_file_stops():
    with pytest.raises(ValueError):
        submit.npm_packages('{"lockfileVersion": 1, "dependencies": {}}')


def test_the_snapshot_of_this_repository():
    now = datetime.datetime(2026, 12, 29, 8, 0, tzinfo=datetime.timezone.utc)
    body = submit.snapshot(ROOT, ENV, now)
    assert body["scanned"] == "2026-12-29T08:00:00Z"
    assert set(body["manifests"]) == {
        "apps/toy-api/requirements.txt", "apps/toy-worker/requirements.txt",
        "apps/toy-frontend/package-lock.json"}
    assert "vendor/" not in json.dumps(body["manifests"])
    assert all(m["resolved"] for m in body["manifests"].values())


def test_every_list_under_vendor_is_sent():
    there = {p.relative_to(ROOT).as_posix() for name in ("requirements*.txt", "package-lock.json")
             for p in (ROOT / "vendor").rglob(name)}
    assert there == set(submit.LISTS)

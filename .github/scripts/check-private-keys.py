"""Fail if a private key is in the files, or in anything a pull request's commits bring.

Usage:
  python3 .github/scripts/check-private-keys.py                # the files as they are now
  python3 .github/scripts/check-private-keys.py <base> <head>  # also every commit in base..head

Why every commit: a push uploads each commit. A key added in one commit and taken out in the next
is not in the final files, and is on GitHub all the same. So with <base> and <head> this reads
every file version and every commit message that head has and base has not.

Exit: 0 nothing found · 1 a key was found · 2 usage or read error (NOTHING was checked).

No secret is read, and the key itself is never printed. The code below is the scan of
panc88/watcher, unchanged (dev-blueprint #60).
"""

import re
import subprocess
import sys

PATTERN = re.compile(rb"-----BEGIN [A-Z ]*PRIVATE KEY-----")


def stop(message):
    print("check-private-keys: ERROR: " + message, file=sys.stderr)
    print("RESULT: NOT CHECKED (exit 2)", file=sys.stderr)
    sys.exit(2)


def git(*args, data=None):
    done = subprocess.run(["git", *args], input=data, capture_output=True)
    if done.returncode != 0:
        stop("git " + args[0] + " failed")
    return done.stdout


def holds_key(data):
    # NUL bytes are dropped first, so text stored as UTF-16 is read too.
    return PATTERN.search(data.replace(b"\0", b"")) is not None


def scan_files():
    """The tracked files as they are in the folder now."""
    names = [name for name in git("ls-files", "-z").split(b"\0") if name]
    bad = []
    for name in names:
        shown = name.decode("utf-8", errors="replace")
        try:
            with open(name, "rb") as handle:
                data = handle.read()
        except OSError:
            bad.append(shown + " (unreadable)")
            continue
        if holds_key(data):
            bad.append(shown)
    return len(names), bad


def commit_of(ref):
    done = subprocess.run(["git", "rev-parse", "--verify", "--quiet", ref + "^{commit}"], capture_output=True)
    if done.returncode != 0:
        stop("not a commit: " + ref[:40])
    return done.stdout.decode().strip()


def scan_range(base, head):
    """Every file version and commit message that head has and base has not."""
    base, head = commit_of(base), commit_of(head)
    if not git("rev-list", base + ".." + head).strip():
        stop("base..head holds no commit: nothing to check (are the two the right way round?)")

    names = {}
    for line in git("rev-list", "--objects", base + ".." + head).splitlines():
        sha, _, name = line.partition(b" ")
        names.setdefault(sha.decode(), name.decode("utf-8", errors="replace"))

    # One git process reads them all: "<sha> <type> <size>", the content, a line end.
    out = git("cat-file", "--batch", data="".join(sha + "\n" for sha in names).encode())
    bad, read, at = [], 0, 0
    for sha in names:
        end = out.index(b"\n", at)
        header = out[at:end].split()
        if len(header) != 3 or header[0].decode() != sha:
            stop("cannot read object " + sha[:12])
        kind, size = header[1], int(header[2])
        data = out[end + 1 : end + 1 + size]
        at = end + 1 + size + 1
        if kind == b"commit":
            read += 1
            if holds_key(data):
                bad.append("the message of commit " + sha[:12])
        elif kind == b"blob":
            read += 1
            if holds_key(data):
                bad.append((names[sha] or "a file") + " (version " + sha[:12] + ")")
    return read, bad


if len(sys.argv) not in (1, 3):
    stop("give no argument, or <base> <head>")

count, found = scan_files()
print(f"files now: {count} read")
if len(sys.argv) == 3:
    count, more = scan_range(sys.argv[1], sys.argv[2])
    print(f"commits in the change: {count} file versions and messages read")
    found += [item for item in more if item not in found]

if found:
    print("Private key found in: " + ", ".join(found))
    print("RESULT: FAIL (exit 1). The key is not printed. If it is real, it must be replaced: it is on GitHub.")
    sys.exit(1)
print("RESULT: PASS (exit 0)")

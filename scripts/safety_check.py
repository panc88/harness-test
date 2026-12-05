"""Fail if a tracked file contains a private key or a pattern that must never be committed.

The extra pattern (for example my home address) comes from the repository secret
FORBIDDEN_PATTERN and is never printed. Usage: python scripts/safety_check.py
"""

import os
import re
import subprocess
import sys

files = [
    name
    for name in subprocess.run(
        ["git", "ls-files", "-z"], capture_output=True, text=True, check=True
    ).stdout.split("\0")
    if name
]

patterns = [re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----")]
extra = os.environ.get("FORBIDDEN_PATTERN", "").strip()
if extra:
    patterns.append(re.compile(extra, re.IGNORECASE))

bad = []
for name in files:
    try:
        text = open(name, encoding="utf-8", errors="ignore").read()
    except OSError:
        bad.append(name + " (unreadable)")
        continue
    if any(p.search(text) for p in patterns):
        bad.append(name)

if bad:
    print("Forbidden content found in:", ", ".join(bad))
    sys.exit(1)
print(f"Safety check passed on {len(files)} files.")

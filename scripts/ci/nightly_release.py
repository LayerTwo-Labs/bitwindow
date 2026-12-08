#!/usr/bin/env python3
"""Bump the patch version of each client that changed since its last release.

A client's last release is the newest commit that changed the version line of
its pubspec.yaml. Prints the bumped clients as a JSON list.

Usage: nightly_release.py [REPO_ROOT]
"""

import json
import os
import re
import subprocess
import sys

SHARED = [
    "scripts/",
    "sail_ui/",
    "sidechain_core/",
    "third_party/",
    "sidechain-orchestrator/",
    "sqlitemigrate/",
]

SIDECHAINS = ["thunder", "truthcoin", "photon", "bitnames", "bitassets", "zside", "coinshift"]

# The same paths as the client filters in .github/workflows/build.yml.
CLIENT_PATHS = {
    **{client: [f"{client}/", *SHARED] for client in SIDECHAINS},
    "bitwindow": [
        "bitwindow/",
        "thunder_bridge/",
        "coinnews/codec/",
        "coinnews/server/",
        *[f"{client}/" for client in SIDECHAINS],
        *SHARED,
    ],
}

VERSION_LINE = re.compile(r"^version: (\d+)\.(\d+)\.(\d+)$", re.MULTILINE)


def git(root, *args):
    return subprocess.run(["git", *args], cwd=root, check=True, capture_output=True, text=True).stdout


def last_release(root, client):
    commit = git(root, "log", "-1", "--format=%H", "-G^version:", "--", f"{client}/pubspec.yaml").strip()
    if not commit:
        raise RuntimeError(f"no commit sets the version of {client}/pubspec.yaml")
    return commit


def changed(root, client):
    files = git(root, "diff", "--name-only", last_release(root, client), "HEAD").splitlines()
    return any(f.startswith(tuple(CLIENT_PATHS[client])) for f in files)


def bump(root, client):
    path = os.path.join(root, client, "pubspec.yaml")
    with open(path, encoding="utf-8") as f:
        text = f.read()
    match = VERSION_LINE.search(text)
    if not match:
        raise RuntimeError(f"{path} has no version line of the form x.y.z")
    major, minor, patch = match.groups()
    new = f"version: {major}.{minor}.{int(patch) + 1}"
    with open(path, "w", encoding="utf-8") as f:
        f.write(text[: match.start()] + new + text[match.end() :])


def nightly_release(root):
    bumped = [client for client in CLIENT_PATHS if changed(root, client)]
    for client in bumped:
        bump(root, client)
    return bumped


if __name__ == "__main__":
    print(json.dumps(nightly_release(sys.argv[1] if len(sys.argv) > 1 else ".")))

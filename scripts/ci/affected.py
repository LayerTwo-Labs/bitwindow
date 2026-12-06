#!/usr/bin/env python3
"""Print, as a JSON list, the packages that a set of changed files affects.

Usage: git diff --name-only BASE HEAD | affected.py {dart,go} [REPO_ROOT]
"""

import json
import os
import re
import sys

DART_PACKAGES = [
    "sidechain_core",
    "sail_ui",
    "thunder",
    "truthcoin",
    "photon",
    "bitnames",
    "bitassets",
    "zside",
    "bitwindow",
    "coinshift",
    "thunder_bridge",
]

GO_MODULES = [
    "bitwindow/server",
    "sidechain-orchestrator",
    "dc-hub/server",
    "ecash-broadcaster",
    "fulcrum-proxy",
    "difficulty",
    "sqlitemigrate",
    "coinnews/codec",
    "coinnews/server",
]

# A change to one of these files affects every package of that kind.
GLOBAL_FILES = {
    "dart": {
        ".github/workflows/dart.yml",
        "analysis_options.yaml",
        "scripts/sync-path-dep-versions.sh",
        "scripts/ci/affected.py",
    },
    "go": {
        ".github/workflows/go.yml",
        "scripts/ci/affected.py",
    },
}

MANIFEST = {"dart": "pubspec.yaml", "go": "go.mod"}
DEP_PATTERN = {
    "dart": re.compile(r"^\s*path:\s*['\"]?(\.\.?/[^'\"\s]+)"),
    "go": re.compile(r"=>\s*(\.\.?/\S+)"),
}


def find_roots(repo, manifest):
    roots = set()
    for dirpath, dirnames, filenames in os.walk(repo):
        dirnames[:] = [d for d in dirnames if not d.startswith(".") and d not in ("build", "node_modules")]
        if manifest in filenames:
            roots.add(os.path.relpath(dirpath, repo).replace(os.sep, "/"))
    return roots


def local_deps(repo, root, kind, roots):
    deps = set()
    with open(os.path.join(repo, root, MANIFEST[kind]), encoding="utf-8") as f:
        for line in f:
            match = DEP_PATTERN[kind].search(line)
            if not match:
                continue
            dep = os.path.normpath(os.path.join(root, match.group(1))).replace(os.sep, "/")
            if dep in roots:
                deps.add(dep)
    return deps


def owner(path, roots):
    best = None
    for root in roots:
        if path.startswith(root + "/") and (best is None or len(root) > len(best)):
            best = root
    return best


def affected(kind, changed, repo):
    candidates = DART_PACKAGES if kind == "dart" else GO_MODULES
    if any(path in GLOBAL_FILES[kind] for path in changed):
        return list(candidates)

    roots = find_roots(repo, MANIFEST[kind])
    # A nested root of another kind (bitwindow/server in bitwindow) owns its own files.
    other = find_roots(repo, MANIFEST["go" if kind == "dart" else "dart"])
    all_roots = roots | other

    touched = {owner(path, all_roots) for path in changed} & roots
    deps = {root: local_deps(repo, root, kind, roots) for root in roots}

    def reaches(root, seen):
        if root in touched:
            return True
        seen.add(root)
        return any(reaches(dep, seen) for dep in deps[root] if dep not in seen)

    return [pkg for pkg in candidates if pkg in roots and reaches(pkg, set())]


def main():
    if len(sys.argv) not in (2, 3) or sys.argv[1] not in MANIFEST:
        sys.exit(__doc__.strip())
    repo = sys.argv[2] if len(sys.argv) == 3 else "."
    changed = [line.strip() for line in sys.stdin if line.strip()]
    print(json.dumps(affected(sys.argv[1], changed, repo)))


if __name__ == "__main__":
    main()

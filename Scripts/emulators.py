#!/usr/bin/env python3
"""Compares the emulator versions in the README with the latest ones upstream.

    Scripts/emulators.py            print the comparison
    Scripts/emulators.py --issues   also open a GitHub issue for each newer version, once

Exits 1 when a version could not be read.
"""

import json
import os
import re
import subprocess
import sys
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

README = Path(__file__).resolve().parent.parent / "README.md"


def fetch(url):
    headers = {"User-Agent": "emulator-version-check"}
    token = os.environ.get("GH_TOKEN")
    if token and url.startswith("https://api.github.com/"):
        headers["Authorization"] = f"Bearer {token}"
    for attempt in range(3):
        try:
            request = urllib.request.Request(url, headers=headers)
            with urllib.request.urlopen(request, timeout=15) as response:
                return response.read().decode()
        except OSError:
            if attempt == 2:
                raise
            time.sleep(2)


def key(version):
    """2609b sorts after 2609, and 1.0.0.03 equals 1.0.0.3."""
    return [(int(number), letter) for number, letter in re.findall(r"(\d+)([a-z]?)", version)]


def newest(names, pattern):
    return max((m[1] for m in (re.fullmatch(pattern, name) for name in names) if m), key=key)


def release(repo):
    """The release GitHub marks as latest, which is never a prerelease."""
    return json.loads(fetch(f"https://api.github.com/repos/{repo}/releases/latest"))["tag_name"].removeprefix("v")


def tag(repo, pattern):
    tags = json.loads(fetch(f"https://api.github.com/repos/{repo}/tags?per_page=100"))
    return newest([tag["name"] for tag in tags], pattern)


def homebrew(formula):
    return json.loads(fetch(f"https://formulae.brew.sh/api/formula/{formula}.json"))["versions"]["stable"]


def blastem():
    lines = fetch("https://www.retrodev.com/repos/blastem/raw-tags").splitlines()
    return newest([line.split("\t")[0] for line in lines], r"v(\d+(?:\.\d+)+)")


def fbneo():
    """FinalBurn Neo has no numbered releases for the SDL2 port, so its source says the version."""
    header = fetch("https://raw.githubusercontent.com/finalburnneo/FBNeo/master/src/burn/version.h")
    major, minor, beta, alpha = (
        int(re.search(rf"#define VER_{part}\s+(\d+)", header)[1]) for part in ("MAJOR", "MINOR", "BETA", "ALPHA")
    )
    return f"{major}.{minor}.{beta}.{alpha:02}"


# Each emulator by its name in the README: how to read its latest version, and the page to open.
SOURCES = {
    # DuckStation's latest release is a rolling one without a number.
    "DuckStation": (lambda: tag("stenzek/duckstation", r"v(0\.1-\d+)"), "https://github.com/stenzek/duckstation/releases"),
    "PCSX2": (lambda: release("PCSX2/pcsx2"), "https://github.com/PCSX2/pcsx2/releases/latest"),
    "Flycast": (lambda: release("flyinghead/flycast"), "https://github.com/flyinghead/flycast/releases/latest"),
    "Dolphin": (lambda: tag("dolphin-emu/dolphin", r"(\d{4}[a-z]?)"), "https://dolphin-emu.org/download/"),
    "Mupen64Plus": (lambda: homebrew("mupen64plus"), "https://formulae.brew.sh/formula/mupen64plus"),
    "Mesen": (lambda: release("SourMesen/Mesen2"), "https://github.com/SourMesen/Mesen2/releases/latest"),
    "BlastEm": (blastem, "https://www.retrodev.com/repos/blastem/tags"),
    "Ymir": (lambda: release("StrikerX3/Ymir"), "https://github.com/StrikerX3/Ymir/releases/latest"),
    "FinalBurn Neo (SDL2 port)": (fbneo, "https://github.com/finalburnneo/FBNeo/commits/master/src/burn/version.h"),
    "MAME": (lambda: homebrew("mame"), "https://formulae.brew.sh/formula/mame"),
}


def tested_versions():
    section = README.read_text().split("## Supported emulators")[1].split("\n## ")[0]
    rows = [[cell.strip() for cell in line.strip("|").split("|")] for line in section.splitlines() if line.startswith("|")]
    # The names are links to the emulators' sites.
    return {re.sub(r"\[([^]]+)\]\([^)]*\)", r"\1", row[0]): row[-1] for row in rows[2:]}


def read_latest(name):
    try:
        version = SOURCES[name][0]()
        if not key(version):
            raise ValueError(f"no version in {version!r}")
        return version, None
    except Exception as error:
        return None, f"{type(error).__name__}: {error}"


def open_issue(name, tested, latest, existing):
    title = f"{name} {latest} is available"
    if title in existing:
        return
    body = f"The README lists {name} {tested}. The latest version is {latest}.\n\n{SOURCES[name][1]}"
    subprocess.run(["gh", "issue", "create", "--title", title, "--body", body], check=True)


def main():
    tested = tested_versions()
    if tested.keys() != SOURCES.keys():
        sys.exit(f"The README and SOURCES differ: {', '.join(sorted(tested.keys() ^ SOURCES.keys()))}")

    with ThreadPoolExecutor() as pool:
        results = dict(zip(tested, pool.map(read_latest, tested)))

    newer, failed = [], False
    for name, version in tested.items():
        latest, error = results[name]
        if error:
            failed = True
            status = f"FAILED ({error})"
        elif key(latest) > key(version):
            newer.append(name)
            status = f"{latest}  NEW"
        else:
            status = latest
        print(f"{name:<27}{version:<12}{status}")

    if "--issues" in sys.argv[1:] and newer:
        # Closed issues count too, so closing one is how to skip a version.
        listed = subprocess.run(["gh", "issue", "list", "--state", "all", "--limit", "1000", "--json", "title"],
                                check=True, capture_output=True, text=True).stdout
        existing = {issue["title"] for issue in json.loads(listed)}
        for name in newer:
            open_issue(name, tested[name], results[name][0], existing)

    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Build relocatable Tractatus archives with local, pinned dependencies."""

import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import tarfile
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
# Read the same release number that package-vc reports after installation.
VERSION = re.search(r"^;; Version: ([0-9.]+)$",
                    (ROOT / "lispm-tractatus.el").read_text(encoding="utf8"), re.M)[1]
# Full GNU distribution, including the SVG and XML DLLs, as listed in the
# upstream emacs-30.2-sha256sum.txt alongside the archive.
WINDOWS_SHA256 = "414d3a1a21147af257ebd98bdd15976fdcb5ed0563f6de89f76d4a4b5dad9c72"


def assemble(app, ui):
    """Stage only the reader and required runtime assets under APP."""
    app.mkdir()
    for source in ROOT.glob("lispm-tractatus*.el"):
        shutil.copyfile(source, app / source.name)
    for name in ("graph.json", "README.md", "COPYING", "lispm-ui.rev",
                 "macos/lispm-tractatus-standalone.el", "macos/NOTICES.md",
                 "macos/book.svg", "packaging/start.el"):
        shutil.copyfile(ROOT / name, app / Path(name).name)
    shutil.copytree(ROOT / "src", app / "src")
    # Never copy a developer's local caches, bytecode or version control data.
    sdk = app / "lispm-ui"
    sdk.mkdir()
    for name in ("LICENSE", "lispm-ui.el", "lispm-kit-app.el"):
        if not (ui / name).is_file():
            raise SystemExit(f"Missing {name} in LISPM_UI={ui}")
    shutil.copyfile(ui / "LICENSE", sdk / "LICENSE")
    for source in ui.glob("*.el"):
        shutil.copyfile(source, sdk / source.name)
    for name in ("i18n", "icons"):
        shutil.copytree(ui / name, sdk / name, ignore=shutil.ignore_patterns(".*", "*.elc"))


def windows(app, runtime):
    """Package the Windows launcher with an intact, checksum-verified Emacs."""
    if not runtime or hashlib.sha256(runtime.read_bytes()).hexdigest() != WINDOWS_SHA256:
        raise SystemExit("Pass the original GNU emacs-30.2.zip with --runtime")
    cmd = (ROOT / "packaging/windows.cmd").read_text(encoding="ascii")
    (app / "Tractatus.cmd").write_bytes(cmd.replace("\n", "\r\n").encode("ascii"))
    with zipfile.ZipFile(runtime) as archive:
        for name in ("bin/emacs.exe", "bin/runemacs.exe", "bin/librsvg-2-2.dll"):
            archive.getinfo(name)
        archive.extractall(app / "runtime")
    return Path(shutil.make_archive(str(DIST / f"Tractatus-{VERSION}-windows-x64"),
                                    "zip", app.parent, app.name))


def unix(app):
    """Preserve Unix permissions and use the host's Emacs on Linux or FreeBSD."""
    shutil.copyfile(ROOT / "packaging/tractatus", app / "tractatus")
    (app / "tractatus").chmod(0o755)
    output = DIST / f"Tractatus-{VERSION}-unix.tar.gz"
    with tarfile.open(output, "w:gz") as archive:
        archive.add(app, arcname=app.name)
    return output


def main():
    """Build one selected archive in a temporary tree outside the repository."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("unix", "windows"))
    parser.add_argument("--runtime", type=Path, help="Official Windows Emacs ZIP")
    args = parser.parse_args()
    ui = Path(os.environ.get("LISPM_UI", ROOT.parent / "lispm-ui")).resolve()
    DIST.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as staging:
        app = Path(staging) / "Tractatus"
        assemble(app, ui)
        print(windows(app, args.runtime) if args.target == "windows" else unix(app))


if __name__ == "__main__":
    main()

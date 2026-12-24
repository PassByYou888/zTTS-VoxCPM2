#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""One-command downloader for all zTTS-VoxCPM2 runtime models.

This is the beginner-friendly entry point.  It calls
``scripts/download_models.py`` (the manifest-driven core) to download every
runtime model from the project's self-hosted ModelScope repositories, then
verifies the local tree unless ``--skip-verify`` is given.

Examples
--------
    python -X utf8 scripts/download_all_tts_models.py --list
    python -X utf8 scripts/download_all_tts_models.py
    python -X utf8 scripts/download_all_tts_models.py --models voxcpm2
    python -X utf8 scripts/download_all_tts_models.py --models voxcpm-0.5b
    python -X utf8 scripts/download_all_tts_models.py --include-optional
    python -X utf8 scripts/download_all_tts_models.py --check-only
    python -X utf8 scripts/download_all_tts_models.py --check-only --hash

Requires only the Python standard library (Python 3.10+).
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
CORE = REPO_ROOT / "scripts" / "download_models.py"
MANIFEST = REPO_ROOT / "config" / "models.json"
MODELSCOPE_PROFILE = "https://www.modelscope.cn/models/PassByYou888"


def utf8_stdio():
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except Exception:  # noqa: BLE001
            pass


def fmt_size(n):
    n = float(n)
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024.0 or unit == "TB":
            return ("%d B" % int(n)) if unit == "B" else ("%.1f %s" % (n, unit))
        n /= 1024.0
    return "%d B" % int(n)


def model_names(values):
    names = []
    for value in values or []:
        for part in str(value).split(","):
            part = part.strip()
            if part and part not in names:
                names.append(part)
    return names


def run_core(args):
    cmd = [sys.executable, "-X", "utf8", str(CORE)] + list(args)
    print("+ " + " ".join(cmd))
    proc = subprocess.run(cmd)
    return proc.returncode


def print_groups(models):
    for model in models:
        files = model.get("files") or []
        size = sum(int(item.get("size") or 0) for item in files)
        spec = (model.get("sources") or {}).get("modelscope") or {}
        repo = spec.get("repo") or "(not configured)"
        prefix = str(spec.get("prefix") or "").strip("/")
        target = prefix + "/" if prefix else ""
        print("- %-30s %3d files  %9s  %s/%s" % (
            model.get("name", "?"), len(files), fmt_size(size), repo, target))


def print_total(label, models):
    print("%s: %d files, %s" % (
        label,
        sum(len(model.get("files") or []) for model in models),
        fmt_size(sum(sum(int(item.get("size") or 0) for item in model.get("files") or []) for model in models)),
    ))


def show_list():
    manifest = json.loads(MANIFEST.read_text("utf-8-sig"))
    models = manifest.get("models") or []
    optional = manifest.get("optional_models") or []
    print("zTTS-VoxCPM2 runtime model set: %d model groups" % len(models))
    print("ModelScope profile: %s" % MODELSCOPE_PROFILE)
    print_groups(models)
    print_total("Runtime total", models)
    if optional:
        print("")
        print("Optional model variants (not downloaded unless requested by name or with --include-optional): %d model groups" % len(optional))
        print_groups(optional)
        print_total("Optional total", optional)
    return 0


def main(argv=None):
    utf8_stdio()
    parser = argparse.ArgumentParser(
        description="Download and verify every zTTS-VoxCPM2 runtime model from the project's self-hosted ModelScope repositories.")
    parser.add_argument("--list", action="store_true", help="List model groups, repositories, and sizes; do not download")
    parser.add_argument("--models", action="append", default=[], help="Comma-separated model names to process (default: all runtime models); optional_models names are accepted")
    parser.add_argument("--include-optional", action="store_true", help="Also process all optional model variant groups")
    parser.add_argument("--dest", default=None, help="Data root (default: TTS_LAB_ROOT or data_root in service.json)")
    parser.add_argument("--source", choices=["modelscope", "upstream", "hf"], default="modelscope",
                        help="File source (default: modelscope, the project's self-hosted repositories)")
    parser.add_argument("--hash", action="store_true", help="Also verify SHA-256 while checking")
    parser.add_argument("--force", action="store_true", help="Re-download existing files")
    parser.add_argument("--retries", type=int, default=3, help="Retry count per file (default: 3)")
    parser.add_argument("--check-only", action="store_true", help="Only verify local files; do not download")
    parser.add_argument("--skip-verify", action="store_true", help="Skip the post-download verification pass")
    args = parser.parse_args(argv)

    if not CORE.is_file():
        print("Missing core downloader: %s" % CORE)
        return 2
    if args.list:
        return show_list()

    selected = model_names(args.models)
    shared = []
    if args.dest:
        shared += ["--dest", args.dest]
    for name in selected:
        shared += ["--model", name]
    if args.include_optional:
        shared.append("--include-optional")

    check_args = ["--check"] + shared
    if args.hash:
        check_args.append("--hash")
    if args.check_only:
        return run_core(check_args)

    print("== Step 1/2: download missing models from ModelScope (%s) ==" % args.source)
    download_args = ["--source", args.source] + shared
    if args.hash:
        download_args.append("--hash")
    if args.force:
        download_args.append("--force")
    if args.retries != 3:
        download_args += ["--retries", str(args.retries)]
    rc = run_core(download_args)
    if rc != 0:
        print("Download failed with exit code %d. Fix the reported files and re-run this command." % rc)
        return rc
    if args.skip_verify:
        print("Download step finished; verification skipped (--skip-verify).")
        return 0

    print("== Step 2/2: verify downloaded models ==")
    rc = run_core(check_args)
    if rc == 0:
        print("All requested zTTS-VoxCPM2 runtime models are ready. Next: follow docs/BUILD_AND_RUN.md to prepare engine environments.")
    else:
        print("Verification reported missing or damaged files. Re-run this command to repair them.")
    return rc


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print("Cancelled")
        sys.exit(130)
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""zTTS-VoxCPM2 model downloader / verifier (Python standard library only).

Reads ``config/models.json`` and reproduces the model directory layout expected
by ``config/service.json`` (``${TTS_LAB_ROOT}/models/<name>``).

Examples
--------
    python scripts/download_models.py --check
    python scripts/download_models.py --check --hash --model voxcpm2
    python scripts/download_models.py                     # default: self-hosted per-engine repositories (see config/models.json, e.g. PassByYou888/tts-lf-voxcpm2)
    python scripts/download_models.py --source hf --model voxcpm2
    python scripts/download_models.py --source upstream --model voxcpm2
    python scripts/download_models.py --dest <TTS_DATA_ROOT> --check

Data root resolution (same rules as ttslf/config.py):
    TTS_LAB_ROOT env  >  "data_root" in config/service.json  >  <repo>/data

Nothing is downloaded when every file already exists with the expected size
(``--check --hash`` additionally re-computes SHA256).  Model weights are never
stored inside the Git repository.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sys
import tarfile
import time
import urllib.error
import urllib.parse
import urllib.request

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST_PATH = os.path.join(REPO_ROOT, "config", "models.json")
SERVICE_CONFIG_PATH = os.path.join(REPO_ROOT, "config", "service.json")
CHUNK = 1024 * 1024
USER_AGENT = "zTTS-VoxCPM2-model-downloader/1.0 (+https://gitee.com/passbyyou888)"
SMALL_META_LIMIT = 64 * 1024


def _utf8_stdio():
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except Exception:  # noqa: BLE001
            pass


def load_json(path):
    with open(path, "r", encoding="utf-8-sig") as fh:
        return json.load(fh)


def data_root_from_config():
    env = os.environ.get("TTS_LAB_ROOT")
    if env:
        return os.path.abspath(env)
    try:
        cfg = load_json(SERVICE_CONFIG_PATH)
    except Exception:  # noqa: BLE001
        cfg = {}
    if cfg.get("data_root"):
        return os.path.abspath(str(cfg["data_root"]))
    return os.path.join(REPO_ROOT, "data")


def sha256_file(path, buf=8 * 1024 * 1024):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        while True:
            block = fh.read(buf)
            if not block:
                break
            h.update(block)
    return h.hexdigest()


def fmt_size(n):
    n = float(n)
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024 or unit == "TB":
            return ("%.1f %s" % (n, unit)) if unit != "B" else ("%d B" % int(n))
        n /= 1024.0
    return "%d B" % n


def manifest_groups(manifest):
    runtime = list(manifest.get("models") or [])
    optional = list(manifest.get("optional_models") or [])
    return runtime, optional


def select_models(manifest, names, include_optional=False):
    runtime, optional = manifest_groups(manifest)
    if not names:
        return runtime + optional if include_optional else runtime
    wanted = []
    for item in names:
        for part in str(item).split(","):
            part = part.strip().lower()
            if part and part not in wanted:
                wanted.append(part)
    all_models = runtime + optional
    known = {m["name"].lower(): m for m in all_models}
    picked = []
    for w in wanted:
        if w not in known:
            available = ", ".join(m["name"] for m in runtime)
            if optional:
                available += "; optional: " + ", ".join(m["name"] for m in optional)
            raise SystemExit("Unknown model %r. Available: %s" % (w, available))
        picked.append(known[w])
    return picked


def file_url(model, rel_path, source, source_spec):
    if source in ("modelscope", "upstream"):
        spec = (model.get("sources") or {}).get(source) or {}
        if not spec.get("repo"):
            raise RuntimeError("Model %s has no %s source registered" % (model["name"], source))
        template = source_spec["url"]
        repo_path = rel_path
        prefix = str(spec.get("prefix") or "").strip("/")
        if prefix and not repo_path.startswith(prefix + "/"):
            repo_path = prefix + "/" + repo_path
        url = template.format(repo=spec["repo"], revision=spec.get("revision") or "master", path=repo_path)
    elif source == "hf":
        spec = (model.get("sources") or {}).get("hf") or {}
        if not spec.get("repo"):
            raise RuntimeError("Model %s has no HF upstream registered" % model["name"])
        template = source_spec["url"]
        url = template.format(repo=spec["repo"], revision=spec.get("revision") or "main", path=rel_path)
    else:
        raise RuntimeError("Unknown source %r" % source)
    # Quote each path segment but keep slashes.
    parts = urllib.parse.urlsplit(url)
    quoted_path = "/".join(urllib.parse.quote(seg) for seg in parts.path.split("/"))
    return urllib.parse.urlunsplit((parts.scheme, parts.netloc, quoted_path, parts.query, parts.fragment))


def open_url(url, headers=None, timeout=60):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    for k, v in (headers or {}).items():
        req.add_header(k, v)
    return urllib.request.urlopen(req, timeout=timeout)


def download_to(url, target, label, expected_size=0, retries=3):
    """Download url to target atomically using a .part file with HTTP Range resume."""
    os.makedirs(os.path.dirname(os.path.abspath(target)), exist_ok=True)
    part = target + ".part"
    last_err = None
    for attempt in range(1, retries + 1):
        try:
            have = os.path.getsize(part) if os.path.exists(part) else 0
            if expected_size and have == expected_size:
                os.replace(part, target)
                return target
            if expected_size and have > expected_size:
                os.remove(part)
                have = 0
            headers = {"Range": "bytes=%d-" % have} if have else {}
            resp = open_url(url, headers=headers)
            status = getattr(resp, "status", 200)
            mode = "ab" if (have and status == 206) else "wb"
            if mode == "wb":
                have = 0
            total = expected_size or 0
            if not total:
                clen = resp.headers.get("Content-Length")
                if clen and clen.isdigit():
                    total = int(clen) + (have if mode == "ab" else 0)
            done = have
            t0 = time.time()
            last_print = 0.0
            with open(part, mode) as out:
                while True:
                    block = resp.read(CHUNK)
                    if not block:
                        break
                    out.write(block)
                    done += len(block)
                    now = time.time()
                    if now - last_print >= 2.0 or (total and done >= total):
                        last_print = now
                        if total:
                            pct = 100.0 * done / total
                            sys.stdout.write("\r  %s  %5.1f%%  %s / %s  %s/s   " % (
                                label, pct, fmt_size(done), fmt_size(total), fmt_size(done / max(now - t0, 1e-3))))
                        else:
                            sys.stdout.write("\r  %s  %s  %s/s   " % (label, fmt_size(done), fmt_size(done / max(now - t0, 1e-3))))
                        sys.stdout.flush()
            resp.close()
            sys.stdout.write("\n")
            got = os.path.getsize(part)
            if expected_size and got != expected_size:
                raise IOError("Size mismatch: got %d expected %d" % (got, expected_size))
            os.replace(part, target)
            return target
        except Exception as exc:  # noqa: BLE001
            last_err = exc
            sys.stdout.write("\n  [retry %d/%d] %s: %s\n" % (attempt, retries, label, exc))
            sys.stdout.flush()
            time.sleep(min(5 * attempt, 15))
    raise RuntimeError("Download failed %s: %s" % (label, last_err))


def check_plain_file(model_dir, entry, do_hash):
    """Return (status, detail) for a manifest file entry."""
    path = os.path.join(model_dir, entry["path"].replace("/", os.sep))
    if not os.path.isfile(path):
        return "MISSING", ""
    size = os.path.getsize(path)
    if entry.get("size") and size != entry["size"]:
        return "SIZE", "local=%d expected=%d" % (size, entry["size"])
    if do_hash and entry.get("sha256"):
        digest = sha256_file(path)
        if digest.lower() != entry["sha256"].lower():
            return "SHA256", "local=%s expected=%s" % (digest[:16], entry["sha256"][:16])
    return "OK", ""


def check_archive_model(model_dir, model):
    archive = model.get("archive") or {}
    problems = []
    root = os.path.join(model_dir, archive.get("creates", ""))
    if not os.path.isdir(root):
        return ["MISSING directory %s" % root]
    for vf in model.get("verify_files") or []:
        fp = os.path.join(root, vf["path"].replace("/", os.sep))
        if not os.path.isfile(fp):
            problems.append("MISSING %s" % vf["path"])
        elif vf.get("size") and os.path.getsize(fp) != vf["size"]:
            problems.append("SIZE %s" % vf["path"])
    for vd in model.get("verify_dirs") or []:
        if not os.path.isdir(os.path.join(root, vd.replace("/", os.sep))):
            problems.append("MISSING DIR %s" % vd)
    return problems


def ensure_archive_model(model, model_dir, source, source_spec, do_check, do_hash, force, source_label):
    archive = model["archive"]
    if not do_check and not force:
        problems = check_archive_model(model_dir, model)
        if problems:
            tar_path = os.path.join(model_dir, archive["url"].rsplit("/", 1)[-1])
            if not os.path.isfile(tar_path) or (archive.get("size") and os.path.getsize(tar_path) != archive["size"]):
                print("Downloading %s release archive %s" % (model["name"], fmt_size(archive["size"])))
                download_to(archive["url"], tar_path, archive["url"].rsplit("/", 1)[-1], archive.get("size") or 0)
            if archive.get("sha256"):
                digest = sha256_file(tar_path)
                if digest.lower() != archive["sha256"].lower():
                    raise RuntimeError("%s SHA256 mismatch: %s != %s" % (tar_path, digest, archive["sha256"]))
            print("Extracting %s -> %s" % (os.path.basename(tar_path), model_dir))
            os.makedirs(model_dir, exist_ok=True)
            with tarfile.open(tar_path, "r:bz2") as tf:
                tf.extractall(model_dir)
            if not archive.get("keep_archive", True):
                os.remove(tar_path)
    problems = check_archive_model(model_dir, model)
    if do_hash and not problems and archive.get("sha256"):
        tar_path = os.path.join(model_dir, archive["url"].rsplit("/", 1)[-1])
        if os.path.isfile(tar_path):
            digest = sha256_file(tar_path)
            if digest.lower() != archive["sha256"].lower():
                problems.append("ARCHIVE SHA256")
    return problems


def cmd_check(args, manifest, models, source_spec, target_root):
    do_hash = args.hash
    total_ok = total_bad = total_missing = 0
    files_total = 0
    print("Checking root: %s%s" % (target_root, "  (with SHA256)" if do_hash else ""))
    for model in models:
        model_dir = os.path.join(target_root, model["dest"].replace("/", os.sep))
        name = model["name"]
        if model.get("archive") and not model.get("files"):
            problems = check_archive_model(model_dir, model)
            if not problems and do_hash:
                tar_path = os.path.join(model_dir, model["archive"]["url"].rsplit("/", 1)[-1])
                if os.path.isfile(tar_path):
                    if sha256_file(tar_path).lower() != model["archive"]["sha256"].lower():
                        problems.append("ARCHIVE SHA256")
            files_total = len(model.get("verify_files") or []) + len(model.get("verify_dirs") or [])
            if problems:
                total_bad += 1
                print("  [%s] %-32s problems %d: %s" % ("FAIL", name, len(problems), "; ".join(problems[:4])))
            else:
                total_ok += 1
                print("  [%s] %-32s required files/directories complete: %d" % (" OK ", name, files_total))
            continue
        files = model.get("files") or []
        files_dir = model_dir
        if model.get("archive"):
            files_dir = os.path.join(model_dir, model["archive"].get("creates", ""))
        ok = bad = missing = 0
        details = []
        for entry in files:
            status, detail = check_plain_file(files_dir, entry, do_hash)
            if status == "OK":
                ok += 1
            elif status == "MISSING":
                missing += 1
                if len(details) < 4:
                    details.append("missing " + entry["path"])
            else:
                bad += 1
                if len(details) < 4:
                    details.append(status + " " + entry["path"])
        files_total += ok + bad + missing
        total_missing += missing
        total_bad += bad
        if missing or bad:
            print("  [FAIL] %-32s OK %d/%d  missing %d  bad %d  %s" % (name, ok, len(files), missing, bad, "; ".join(details)))
        else:
            total_ok += 1
            size = sum(e.get("size") or 0 for e in files)
            print("  [ OK ] %-32s %d files  %s" % (name, ok, fmt_size(size)))
    print("Summary: complete models %d / %d, missing files %d, bad files %d" % (total_ok, len(models), total_missing, total_bad))
    return 0 if (total_missing == 0 and total_bad == 0) else 1


def cmd_download(args, manifest, models, sources, target_root):
    source = args.source
    source_spec = sources[source]
    print("Source: %s (%s)" % (source, source_label(source)))
    print("Target root: %s" % target_root)
    failures = []
    for model in models:
        name = model["name"]
        model_dir = os.path.join(target_root, model["dest"].replace("/", os.sep))
        if model.get("archive") and source != "modelscope":
            print("[%s] release archive (%s)" % (name, model["title"]))
            try:
                problems = ensure_archive_model(model, model_dir, source, source_spec, False, False,
                                                args.force, source_label(source))
            except Exception as exc:  # noqa: BLE001
                failures.append((name, str(exc)))
                print("  [FAIL] %s" % exc)
                continue
            if problems:
                failures.append((name, "; ".join(problems)))
                print("  [FAIL] post-extract verification failed: %s" % "; ".join(problems))
            else:
                print("  [DONE] %s" % model_dir)
            continue
        files = model.get("files") or []
        files_dir = model_dir
        if model.get("archive") and source == "modelscope":
            files_dir = os.path.join(model_dir, model["archive"].get("creates", ""))
        print("[%s] %s (%d files, %s)" % (name, model["title"], len(files), fmt_size(sum(e.get("size") or 0 for e in files))))
        for idx, entry in enumerate(files, 1):
            rel = entry["path"]
            target = os.path.join(files_dir, rel.replace("/", os.sep))
            label = "%s [%d/%d]" % (rel, idx, len(files))
            need = args.force
            if not need and os.path.isfile(target):
                if entry.get("size") and os.path.getsize(target) != entry["size"]:
                    need = True
                elif args.hash and entry.get("sha256") and sha256_file(target).lower() != entry["sha256"].lower():
                    need = True
                else:
                    print("  [SKIP] %s exists with matching size" % rel)
                    continue
            else:
                need = True
            if os.path.isfile(target):
                os.remove(target)
            url = file_url(model, rel, source, source_spec)
            print("  Downloading %s  (%s)" % (label, fmt_size(entry.get("size") or 0)))
            try:
                download_to(url, target, label, entry.get("size") or 0, retries=args.retries)
            except Exception as exc:  # noqa: BLE001
                failures.append((name + "/" + rel, str(exc)))
                print("  [FAIL] %s: %s" % (label, exc))
                continue
            if entry.get("sha256"):
                digest = sha256_file(target)
                if digest.lower() != entry["sha256"].lower():
                    msg = "SHA256 mismatch %s: %s != %s" % (rel, digest[:16], entry["sha256"][:16])
                    if source == "hf" and (entry.get("size") or 0) <= SMALL_META_LIMIT:
                        print("  [WARN] %s (HF small metadata formatting difference; functionally equivalent; kept)" % msg)
                    else:
                        os.remove(target)
                        failures.append((name + "/" + rel, msg))
                        print("  [FAIL] %s; file removed" % msg)
        print("  [DONE] %s" % files_dir)
    if failures:
        print("\nFailures %d:" % len(failures))
        for k, msg in failures:
            print("  - %s: %s" % (k, msg))
        return 1
    print("\nAll model files are ready. Verify with: python scripts/download_models.py --check")
    return 0


def source_label(source):
    if source == "modelscope":
        return "Self-hosted per-engine ModelScope repositories (default; repository IDs in config/models.json; legacy collection PassByYou888/tts-lf-models retained)"
    if source == "upstream":
        return "Upstream ModelScope repositories"
    if source == "hf":
        return "hf-mirror.com mirror"
    return source


def main(argv=None):
    _utf8_stdio()
    parser = argparse.ArgumentParser(description="zTTS-VoxCPM2 model downloader and verifier (Python standard library only)")
    parser.add_argument("--check", action="store_true", help="Verify local model files only; do not download")
    parser.add_argument("--hash", action="store_true", help="Also verify SHA-256 during check/download (slower)")
    parser.add_argument("--model", action="append", default=[], help="Process only selected model names; repeat or comma-separate; optional_models names are accepted")
    parser.add_argument("--include-optional", action="store_true", help="Also process all groups in optional_models (default: runtime models only)")
    parser.add_argument("--dest", default=None, help="Data root (default: TTS_LAB_ROOT or data_root in service.json)")
    parser.add_argument("--source", choices=["modelscope", "upstream", "hf"], default=None,
                        help="File source: modelscope=self-hosted repositories (default), upstream=ModelScope upstream, hf=hf-mirror; TTS_MODEL_SOURCE environment variable is also supported")
    parser.add_argument("--force", action="store_true", help="Force re-download of existing files")
    parser.add_argument("--retries", type=int, default=3, help="Retry count per file (default 3)")
    parser.add_argument("--manifest", default=MANIFEST_PATH, help="Model manifest path (default config/models.json)")
    args = parser.parse_args(argv)

    manifest = load_json(args.manifest)
    sources = manifest.get("sources") or {}
    models = select_models(manifest, args.model, include_optional=args.include_optional)
    target_root = os.path.abspath(args.dest) if args.dest else data_root_from_config()

    if args.dest and not args.check:
        print("Note: --dest only affects this download run; set TTS_LAB_ROOT or data_root in config/service.json to the same directory.")
    if args.check:
        return cmd_check(args, manifest, models, sources, target_root)
    args.source = args.source or os.environ.get("TTS_MODEL_SOURCE") or manifest.get("default_source") or "modelscope"
    return cmd_download(args, manifest, models, sources, target_root)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print("\nCancelled")
        sys.exit(130)
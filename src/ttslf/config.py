# -*- coding: utf-8 -*-
"""Configuration for the zTTS-VoxCPM2 service.

Everything machine-specific lives in ``config/service.json`` (override with the
``TTS_LF_CONFIG`` environment variable or ``--config``).  The repository root is
derived from this file's location, so the tree can be copied to another machine
and only that one JSON file needs editing.
"""

from __future__ import annotations

import json
import os
import sys
from typing import Any, Dict, Optional

# ---------------------------------------------------------------------------
# Fixed identity of the service on the LingoFuse mesh.
# ---------------------------------------------------------------------------
SERVICE_APP_NAME = "TTS"
DEFAULT_ENDPOINT = "ipc:tts"

# API names exposed by the service.  The Pascal client mirrors this list in
# clients/pascal/TTS.Protocol.pas; keep both in step.
API_INFO = "tts.info"
API_HEALTH = "tts.health"
API_LIST_ENGINES = "tts.list_engines"
API_LIST_VOICES = "tts.list_voices"
API_SYNTHESIZE = "tts.synthesize"
API_PING = "tts.ping"
API_BYE = "tts.bye"
API_SHUTDOWN = "tts.shutdown"


def repo_root() -> str:
    """Root of the zTTS-VoxCPM2 tree (this file is <root>/src/ttslf/config.py)."""
    return os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def _read_json(path: str) -> Dict[str, Any]:
    try:
        with open(path, "r", encoding="utf-8-sig") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else {}
    except Exception:  # noqa: BLE001 - a missing or broken file is reported by caller
        return {}


def config_path(explicit: Optional[str] = None) -> str:
    if explicit:
        return os.path.abspath(explicit)
    env = os.environ.get("TTS_LF_CONFIG")
    if env:
        return os.path.abspath(env)
    return os.path.join(repo_root(), "config", "service.json")


def _resolve(path: Optional[str]) -> Optional[str]:
    """Resolve a possibly-relative path against the repository root."""
    if not path:
        return path
    if os.path.isabs(path):
        return os.path.normpath(path)
    return os.path.abspath(os.path.join(repo_root(), path))


def _expand(value: Any, data_root_path: str) -> Any:
    """Expand ``${TTS_LAB_ROOT}`` / ``${REPO_ROOT}`` / environment variables."""
    if isinstance(value, str):
        value = value.replace("${TTS_LAB_ROOT}", data_root_path)
        value = value.replace("${REPO_ROOT}", repo_root())
        return os.path.expandvars(value)
    if isinstance(value, list):
        return [_expand(v, data_root_path) for v in value]
    if isinstance(value, dict):
        return {k: _expand(v, data_root_path) for k, v in value.items()}
    return value


def load_config(explicit: Optional[str] = None) -> Dict[str, Any]:
    """Load service.json and normalise defaults; relative paths are resolved."""
    path = config_path(explicit)
    cfg = _read_json(path)
    # Data root (models / engine venvs / repos / outputs).  Precedence:
    # TTS_LAB_ROOT environment variable > "data_root" in service.json >
    # <repo>/data.  service.json spells paths as ${TTS_LAB_ROOT}/... so the
    # same file works on any machine or drive letter.
    env_root = os.environ.get("TTS_LAB_ROOT")
    if env_root:
        data_root = os.path.abspath(env_root)
    elif cfg.get("data_root"):
        data_root = os.path.abspath(str(cfg["data_root"]))
    else:
        data_root = os.path.join(repo_root(), "data")
    cfg["data_root"] = data_root
    cfg = _expand(cfg, data_root)
    cfg.setdefault("app", SERVICE_APP_NAME)
    cfg.setdefault("endpoint", DEFAULT_ENDPOINT)
    cfg.setdefault("out_dir", os.path.join(repo_root(), "out"))
    cfg.setdefault("default_engine", "voxcpm2")
    cfg.setdefault("max_text_chars", 2000)
    cfg.setdefault("worker_start_timeout_s", 240)
    cfg.setdefault("worker_call_timeout_s", 300)
    cfg["config_path"] = path

    for key in ("out_dir", "log_dir"):
        if cfg.get(key):
            cfg[key] = _resolve(cfg[key])

    engines = cfg.get("engines") or {}
    if not isinstance(engines, dict):
        engines = {}
    for name, spec in engines.items():
        if not isinstance(spec, dict):
            continue
        spec.setdefault("id", name)
        for key in ("python", "model_dir", "repo_dir", "models_root", "bert_zh_dir", "bert_en_dir", "bert_multilingual_dir"):
            if spec.get(key):
                spec[key] = _resolve(spec[key])
        aliases = spec.get("aliases") or []
        if isinstance(aliases, str):
            aliases = [aliases]
        spec["aliases"] = [str(a) for a in aliases]
    cfg["engines"] = engines
    return cfg


def engine_aliases(cfg: Dict[str, Any]) -> Dict[str, str]:
    """Map every alias / engine id (lower-case) to the canonical engine id."""
    out: Dict[str, str] = {}
    for name, spec in (cfg.get("engines") or {}).items():
        out[name.lower()] = name
        for alias in spec.get("aliases") or []:
            out[str(alias).lower()] = name
    return out


def lingofuse_source() -> Optional[str]:
    """Directory that holds the ``lingofuse`` package (vendor copy wins)."""
    env = os.environ.get("LF_SRC")
    if env and os.path.isdir(env):
        return os.path.abspath(env)
    vendored = os.path.join(repo_root(), "vendor")
    if os.path.isfile(os.path.join(vendored, "lingofuse", "__init__.py")):
        return vendored
    return None


def ensure_lingofuse_importable() -> str:
    """Put the vendored lingofuse checkout ahead of site-packages."""
    src = lingofuse_source()
    if src:
        while src in sys.path:
            sys.path.remove(src)
        sys.path.insert(0, src)
    import lingofuse  # noqa: WPS433 - imported late: pulls the native DLL

    return os.path.dirname(os.path.abspath(lingofuse.__file__))
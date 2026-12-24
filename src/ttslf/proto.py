# -*- coding: utf-8 -*-
"""Wire protocol shared by the Python TTS service and its clients.

A call carries UTF-8 JSON text.  The Pascal client sends it through
``LF.TDataHandle.WriteStringBytes`` and reads the answer back with
``ReadStringBytes`` - the same convention the laya / CTranslate2-LF bridges
use, which ``lingofuse`` serialises as ``write_json`` / ``read_json``.

Request (everything except ``data`` is optional)::

    {"v":1, "seq":7, "data": { ... }}

Response, success::

    {"ok":true,  "v":1, "api":"tts.synthesize",
     "data":{...}, "meta":{"elapsed_ms":123.4,"uid":"aabb...","ts":1765...}}

Response, failure::

    {"ok":false, "v":1, "api":"tts.synthesize",
     "error":{"code":"ENGINE_NOT_READY","message":"...","detail":"..."},
     "meta":{...}}
"""

from __future__ import annotations

import json
import time
from typing import Any, Dict, Optional, Tuple

PROTOCOL_VERSION = 1

# ---------------------------------------------------------------- error codes
E_BAD_REQUEST = "BAD_REQUEST"
E_UNKNOWN_API = "UNKNOWN_API"
E_UNKNOWN_ENGINE = "UNKNOWN_ENGINE"
E_ENGINE_DISABLED = "ENGINE_DISABLED"
E_ENGINE_NOT_READY = "ENGINE_NOT_READY"
E_MODEL_MISSING = "MODEL_MISSING"
E_MODEL_LOAD_FAILED = "MODEL_LOAD_FAILED"
E_TEXT_EMPTY = "TEXT_EMPTY"
E_TEXT_TOO_LONG = "TEXT_TOO_LONG"
E_INFERENCE_FAILED = "INFERENCE_FAILED"
E_INTERNAL = "INTERNAL"


class ProtocolError(Exception):
    """Raised by handlers to answer with a specific code instead of INTERNAL."""

    def __init__(self, code: str, message: str, detail: Optional[str] = None) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.detail = detail


def dumps(obj: Any) -> str:
    """Compact UTF-8 JSON that keeps non-ASCII readable in logs."""
    return json.dumps(obj, ensure_ascii=False, allow_nan=False, separators=(",", ":"))


def _meta(api: str, uid: str, started: float) -> Dict[str, Any]:
    return {
        "elapsed_ms": round((time.perf_counter() - started) * 1000.0, 3),
        "uid": uid or "",
        "ts": int(time.time()),
        "api": api,
    }


def ok(api: str, data: Any, uid: str = "", started: Optional[float] = None) -> Dict[str, Any]:
    """Build a success envelope."""
    return {
        "ok": True,
        "v": PROTOCOL_VERSION,
        "api": api,
        "data": data if data is not None else {},
        "meta": _meta(api, uid, started if started is not None else time.perf_counter()),
    }


def error(
    api: str,
    code: str,
    message: str,
    detail: Optional[str] = None,
    uid: str = "",
    started: Optional[float] = None,
) -> Dict[str, Any]:
    """Build a failure envelope. ``detail`` is for the operator, not the UI."""
    err: Dict[str, Any] = {"code": code, "message": message}
    if detail:
        err["detail"] = detail[-1500:]
    return {
        "ok": False,
        "v": PROTOCOL_VERSION,
        "api": api,
        "error": err,
        "meta": _meta(api, uid, started if started is not None else time.perf_counter()),
    }


def parse_request(body: Any) -> Tuple[Dict[str, Any], Optional[int]]:
    """Return ``(params, seq)`` from whatever the caller sent.

    Accepts the enveloped form, a bare params object, or ``None`` (no payload).
    ``body`` may arrive as a dict (normal lingofuse path) or as JSON text.
    """
    if body is None:
        return {}, None
    if isinstance(body, (bytes, bytearray)):
        body = bytes(body).rstrip(b"\x00").decode("utf-8", errors="replace")
    if isinstance(body, str):
        text = body.strip("\x00").strip()
        if not text:
            return {}, None
        try:
            body = json.loads(text)
        except Exception as exc:  # noqa: BLE001
            raise ProtocolError(E_BAD_REQUEST, "request body is not valid JSON: %s" % exc)
    if not isinstance(body, dict):
        raise ProtocolError(E_BAD_REQUEST, "request body must be a JSON object")
    seq = body.get("seq")
    if isinstance(seq, bool):
        seq = None
    if not isinstance(seq, int):
        seq = None
    if "data" in body:
        data = body.get("data")
        if data is None:
            return {}, seq
        if not isinstance(data, dict):
            raise ProtocolError(E_BAD_REQUEST, "'data' must be a JSON object")
        return data, seq
    # Bare params: drop protocol keys so a caller can send params directly.
    return {k: v for k, v in body.items() if k not in ("v", "seq")}, seq


def classify(exc: BaseException) -> Tuple[str, str, str]:
    """Map an exception to (code, message, detail)."""
    if isinstance(exc, ProtocolError):
        return exc.code, exc.message, exc.detail or ""
    name = type(exc).__name__
    text = str(exc) or name
    low = text.lower()
    if "out of memory" in low or "cannot allocate" in low:
        return E_MODEL_LOAD_FAILED, "not enough memory to run the model", text
    if name in ("ValueError", "TypeError", "KeyError"):
        return E_BAD_REQUEST, text, ""
    return E_INFERENCE_FAILED, text, ""
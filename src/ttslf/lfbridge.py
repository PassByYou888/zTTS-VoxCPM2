# -*- coding: utf-8 -*-
"""LingoFuse transport for the zTTS-VoxCPM2 service.

Registers the TTS app on the mesh and exposes the tts.* Call APIs.  Caller
bookkeeping (UID / P2PName side data) is recorded for diagnostics only; the
service stays resident until tts.shutdown or a signal.
"""

from __future__ import annotations

import inspect
import os
import threading
import time
import traceback
from typing import Any, Callable, Dict, Optional

from . import config, proto
from .engine import EngineRegistry

try:  # diagnostics-only liveness probe; guarded for older bindings
    config.ensure_lingofuse_importable()
    from lingofuse import _lf_native as _native

    _UID_TYPE = _native.TP2P_UID
    _CHECK_UID = _native.LF_Check_UID

    def uid_alive(uid32: bytes) -> bool:
        if len(uid32) != 32:
            return False
        try:
            return bool(_CHECK_UID(_UID_TYPE(*uid32)))
        except Exception:  # noqa: BLE001
            return False

    LIVENESS_AVAILABLE = True
except Exception:  # noqa: BLE001
    LIVENESS_AVAILABLE = False

    def uid_alive(uid32: bytes) -> bool:  # type: ignore[misc]
        return False


def _accepts_with_input(expose: Callable[..., Any]) -> bool:
    try:
        return "with_input" in inspect.signature(expose).parameters
    except (TypeError, ValueError):
        return False


class TTSService:
    """Registers the LF APIs, serves them, and owns the caller list."""

    def __init__(
        self,
        cfg: Dict[str, Any],
        endpoint: Optional[str] = None,
        logger: Optional[Callable[[str], None]] = None,
        verbose: bool = False,
        engine: Optional[EngineRegistry] = None,
    ) -> None:
        self.cfg = cfg
        self.endpoint = endpoint or cfg.get("endpoint") or config.DEFAULT_ENDPOINT
        self.engine = engine or EngineRegistry(cfg)
        self.log = logger or (lambda msg: print(msg, flush=True))
        self.verbose = verbose
        self._server = None
        self._stop_event = threading.Event()
        self._callers: Dict[str, Dict[str, Any]] = {}
        self._caller_lock = threading.Lock()
        self._current_uid = ""

    # ------------------------------------------------------------- handlers
    def _touch(self, inp: Any) -> str:
        uid_hex = ""
        if inp is not None:
            try:
                uid = inp.get_p2p_uid() or b""
                if len(uid) == 32:
                    uid_hex = bytes(uid).hex()
            except Exception:  # noqa: BLE001 - identity is optional
                uid_hex = ""
        if uid_hex:
            self._current_uid = uid_hex
            with self._caller_lock:
                item = self._callers.get(uid_hex)
                if item is None:
                    self._callers[uid_hex] = {"uid": uid_hex, "first_seen": time.time(), "last_seen": time.time(), "calls": 1}
                else:
                    item["last_seen"] = time.time()
                    item["calls"] += 1
        return uid_hex

    def _current_caller(self) -> str:
        return self._current_uid or ""

    def _invoke(self, api: str, handler: Callable[[Dict[str, Any]], Any], data: Any, inp: Any) -> Dict[str, Any]:
        started = time.perf_counter()
        uid_hex = ""
        try:
            uid_hex = self._touch(inp)
            params, _seq = proto.parse_request(data)
            result = handler(params)
            if self.verbose or api not in (config.API_PING,):
                self.log("[%s] uid=%s ok in %.0f ms" % (api, uid_hex[:8] or "-", (time.perf_counter() - started) * 1000.0))
            return proto.ok(api, result, uid_hex, started)
        except proto.ProtocolError as exc:
            self.log("[%s] %s: %s" % (api, exc.code, exc.message))
            return proto.error(api, exc.code, exc.message, exc.detail, uid_hex, started)
        except Exception as exc:  # noqa: BLE001 - never let a model error kill the loop
            code, message, detail = proto.classify(exc)
            self.log("[%s] %s: %s" % (api, code, message))
            if code == proto.E_INFERENCE_FAILED:
                self.log(traceback.format_exc())
            return proto.error(api, code, message, detail, uid_hex, started)

    def _handle_info(self, _p: Dict[str, Any]) -> Dict[str, Any]:
        data = self.engine.info()
        with self._caller_lock:
            data["clients"] = len(self._callers)
        data["endpoint"] = self.endpoint
        return data

    def _handle_health(self, _p: Dict[str, Any]) -> Dict[str, Any]:
        data = self.engine.health()
        with self._caller_lock:
            data["callers"] = list(self._callers.values())
        data["endpoint"] = self.endpoint
        data["liveness_probe"] = LIVENESS_AVAILABLE
        return data

    def _handle_ping(self, p: Dict[str, Any]) -> Dict[str, Any]:
        d = self.engine.ping()
        d["note"] = p.get("note") or ""
        return d

    def _handle_bye(self, p: Dict[str, Any]) -> Dict[str, Any]:
        uid = self._current_caller()
        removed = False
        with self._caller_lock:
            removed = self._callers.pop(uid, None) is not None
            left = len(self._callers)
        self.log("[tts.service] bye from uid=%s (%s), %d caller(s) left"
                 % (uid[:8] or "-", p.get("reason") or "-", left))
        return {"bye": True, "removed": removed, "callers_left": left}

    def _handle_shutdown(self, p: Dict[str, Any]) -> Dict[str, Any]:
        self.log("[tts.service] shutdown requested (%s)" % (p.get("reason") or "manual"))
        threading.Timer(0.3, self.stop).start()
        return {"accepted": True}

    def _bind(self, server: Any) -> None:
        routes = (
            (config.API_INFO, self._handle_info),
            (config.API_HEALTH, self._handle_health),
            (config.API_LIST_ENGINES, lambda p: self.engine.list_engines()),
            (config.API_LIST_VOICES, self.engine.list_voices),
            (config.API_SYNTHESIZE, self.engine.synthesize),
            (config.API_PING, self._handle_ping),
            (config.API_BYE, self._handle_bye),
            (config.API_SHUTDOWN, self._handle_shutdown),
        )
        side_input = _accepts_with_input(server.expose)
        if not side_input:
            self.log("[tts.service] lingofuse expose() has no with_input: caller tracking disabled")
        for api, handler in routes:
            if side_input:
                server.expose(api, with_input=True)(
                    (lambda h, a: (lambda data=None, *, _inp=None: self._invoke(a, h, data, _inp)))(handler, api)
                )
            else:
                server.expose(api)(
                    (lambda h, a: (lambda data=None: self._invoke(a, h, data, None)))(handler, api)
                )
            self.log("[tts.service] exposed %s" % api)

    # ---------------------------------------------------------------- run
    def start(self) -> None:
        lf_dir = config.ensure_lingofuse_importable()
        self.log("[tts.service] lingofuse %s" % lf_dir)
        from lingofuse import Server  # noqa: WPS433

        app_name = self.cfg.get("app") or config.SERVICE_APP_NAME
        self._server = Server(app_name, "zTTS-VoxCPM2 single-engine text-to-speech service", debug=False)
        self._bind(self._server)
        self._server.start(self.endpoint)
        self.log("[tts.service] listening on %s (app=%s)" % (self.endpoint, app_name))

    def stop(self) -> None:
        self._stop_event.set()
        if self._server is not None:
            try:
                self._server.stop(full_cleanup=True)
            except Exception:  # noqa: BLE001
                self.log(traceback.format_exc(limit=2))
            self._server = None
        try:
            self.engine.shutdown_all()
        except Exception:  # noqa: BLE001
            pass
        # LF keeps non-daemon reader threads, so leave through os._exit.
        os._exit(0)
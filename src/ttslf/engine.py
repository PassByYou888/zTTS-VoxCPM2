# -*- coding: utf-8 -*-
"""Engine registry and worker-process manager for the zTTS-VoxCPM2 service.

Every engine is a separate persistent worker process (one per Python
environment) speaking newline-delimited JSON over stdin/stdout.  That keeps
mutually incompatible dependency pins (torch/transformers/onnx versions) apart
while the LingoFuse-facing service itself is a tiny stdlib process.
"""

from __future__ import annotations

import json
import os
import queue
import subprocess
import sys
import threading
import time
from typing import Any, Dict, List, Optional

from . import config, proto

_EOF = object()


class WorkerProcess:
    """One persistent engine worker subprocess."""

    def __init__(self, name: str, spec: Dict[str, Any], cfg: Dict[str, Any]) -> None:
        self.name = name
        self.spec = spec
        self.cfg = cfg
        self.proc: Optional[subprocess.Popen] = None
        self.info: Dict[str, Any] = {}
        self.last_error: str = ""
        self.stack: List[str] = []
        self._stdout_q: "queue.Queue[Any]" = queue.Queue()
        self._stderr_tail: List[str] = []
        self._stderr_lock = threading.Lock()
        self._lock = threading.Lock()
        self._seq = 0
        self._log_path = ""

    # ------------------------------------------------------------------ state
    def alive(self) -> bool:
        return self.proc is not None and self.proc.poll() is None

    def log_dir(self) -> str:
        d = self.cfg.get("log_dir") or os.path.join(config.repo_root(), "logs")
        os.makedirs(d, exist_ok=True)
        return d

    def stderr_tail(self, n: int = 30) -> str:
        with self._stderr_lock:
            return "".join(self._stderr_tail[-n:])

    # ------------------------------------------------------------------ start
    def _reader_stdout(self) -> None:
        proc = self.proc
        assert proc is not None and proc.stdout is not None
        for raw in proc.stdout:
            try:
                obj = json.loads(raw)
            except Exception:  # noqa: BLE001 - stray output from a model library
                with self._stderr_lock:
                    self._stderr_tail.append("[stdout-nonjson] " + raw[:500])
                    del self._stderr_tail[:-200]
                continue
            self._stdout_q.put(obj)
        self._stdout_q.put(_EOF)

    def _reader_stderr(self) -> None:
        proc = self.proc
        assert proc is not None and proc.stderr is not None
        try:
            with open(self._log_path, "a", encoding="utf-8", errors="replace") as fh:
                for raw in proc.stderr:
                    fh.write(raw)
                    fh.flush()
                    with self._stderr_lock:
                        self._stderr_tail.append(raw)
                        del self._stderr_tail[:-200]
        except Exception:  # noqa: BLE001 - logging must never kill the reader
            pass

    def ensure_started(self) -> None:
        """Spawn the worker if needed and wait for its ``ready`` greeting."""
        with self._lock:
            if self.alive() and self.info:
                return
            if self.alive() and not self.info:
                self._kill_locked()  # half-started process from an earlier attempt
            self._start_locked()

    def _start_locked(self) -> None:
        spec = self.spec
        python = spec.get("python")
        if not python or not os.path.isfile(python):
            raise proto.ProtocolError(
                proto.E_ENGINE_NOT_READY,
                "engine %s python not found: %s" % (self.name, python),
            )
        model_dir = spec.get("model_dir")
        if spec.get("require_model", True) and model_dir and not os.path.isdir(model_dir):
            raise proto.ProtocolError(
                proto.E_MODEL_MISSING,
                "engine %s model directory missing: %s" % (self.name, model_dir),
            )
        root = config.repo_root()
        src = os.path.join(root, "src")
        env = os.environ.copy()
        old = env.get("PYTHONPATH", "")
        env["PYTHONPATH"] = src + (os.pathsep + old if old else "")
        env["PYTHONUTF8"] = "1"
        env["PYTHONIOENCODING"] = "utf-8"

        self._log_path = os.path.join(self.log_dir(), "worker_%s.log" % self.name)
        started = time.time()
        creationflags = 0
        if os.name == "nt":
            creationflags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
        cmd = [
            python,
            "-u",
            "-X",
            "utf8",
            "-m",
            "ttslf.workers.worker_main",
            "--engine",
            self.name,
            "--config",
            self.cfg["config_path"],
        ]
        try:
            self.proc = subprocess.Popen(
                cmd,
                cwd=root,
                env=env,
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                encoding="utf-8",
                errors="replace",
                bufsize=1,
                creationflags=creationflags,
            )
        except Exception as exc:  # noqa: BLE001
            raise proto.ProtocolError(proto.E_ENGINE_NOT_READY, "worker spawn failed: %s" % exc)

        self._stdout_q = queue.Queue()
        self._stderr_tail = []
        self.info = {}
        self.last_error = ""
        threading.Thread(target=self._reader_stdout, name="tts-out-" + self.name, daemon=True).start()
        threading.Thread(target=self._reader_stderr, name="tts-err-" + self.name, daemon=True).start()

        timeout = float(spec.get("start_timeout_s") or self.cfg.get("worker_start_timeout_s") or 240)
        deadline = time.time() + timeout
        while True:
            remain = deadline - time.time()
            if remain <= 0:
                tail = self.stderr_tail()
                self._kill_locked()
                raise proto.ProtocolError(
                    proto.E_ENGINE_NOT_READY,
                    "engine %s worker start timed out after %.0fs" % (self.name, timeout),
                    detail=tail,
                )
            try:
                ev = self._stdout_q.get(timeout=min(1.0, remain))
            except queue.Empty:
                if self.proc.poll() is not None:
                    ev = _EOF
                else:
                    continue
            if ev is _EOF:
                tail = self.stderr_tail()
                code = self.proc.poll()
                self._kill_locked()
                raise proto.ProtocolError(
                    proto.E_MODEL_LOAD_FAILED if code not in (0, None) else proto.E_ENGINE_NOT_READY,
                    "engine %s worker exited during start (code=%s)" % (self.name, code),
                    detail=tail,
                )
            kind = ev.get("event")
            if kind == "ready":
                self.info = ev.get("info") or {}
                self.stack.append("started pid=%s in %.1fs" % (self.proc.pid, time.time() - started))
                del self.stack[:-50]
                return
            if kind == "failed":
                self.last_error = ev.get("error") or "init failed"
                tail = (ev.get("trace") or "") + "\n" + self.stderr_tail()
                self._kill_locked()
                raise proto.ProtocolError(
                    proto.E_MODEL_LOAD_FAILED,
                    "engine %s failed to initialise: %s" % (self.name, self.last_error),
                    detail=tail,
                )
            # ignore other progress events (starting, ...)

    def call(self, cmd: str, timeout: float, **params: Any) -> Dict[str, Any]:
        """Send one command and wait for its response line (single-flight)."""
        self.ensure_started()
        with self._lock:
            if not self.alive() or self.proc is None or self.proc.stdin is None:
                self.info = {}
                raise proto.ProtocolError(proto.E_ENGINE_NOT_READY, "engine %s worker is not running" % self.name)
            self._seq += 1
            mid = self._seq
            msg = {"id": mid, "cmd": cmd}
            msg.update(params)
            try:
                self.proc.stdin.write(json.dumps(msg, ensure_ascii=False) + "\n")
                self.proc.stdin.flush()
            except Exception as exc:  # noqa: BLE001
                self._kill_locked()
                raise proto.ProtocolError(proto.E_ENGINE_NOT_READY, "engine %s write failed: %s" % (self.name, exc))
            deadline = time.time() + timeout
            while True:
                remain = deadline - time.time()
                if remain <= 0:
                    self._kill_locked()
                    raise proto.ProtocolError(
                        proto.E_INFERENCE_FAILED,
                        "engine %s timed out after %.0fs" % (self.name, timeout),
                        detail=self.stderr_tail(),
                    )
                try:
                    ev = self._stdout_q.get(timeout=min(0.5, remain))
                except queue.Empty:
                    if self.proc.poll() is not None:
                        ev = _EOF
                    else:
                        continue
                if ev is _EOF:
                    code = self.proc.poll()
                    tail = self.stderr_tail()
                    self._kill_locked()
                    raise proto.ProtocolError(
                        proto.E_INFERENCE_FAILED,
                        "engine %s worker exited (code=%s)" % (self.name, code),
                        detail=tail,
                    )
                if ev.get("id") != mid:
                    continue  # stale reply
                if ev.get("ok"):
                    return ev.get("data") or {}
                err = ev.get("error") or "engine failed"
                tail = (ev.get("trace") or "") + "\n" + self.stderr_tail(10)
                if "out of memory" in str(err).lower():
                    self._kill_locked()
                raise proto.ProtocolError(proto.E_INFERENCE_FAILED, "engine %s: %s" % (self.name, err), detail=tail)

    def _kill_locked(self) -> None:
        proc = self.proc
        self.proc = None
        self.info = {}
        if proc is not None:
            try:
                if proc.poll() is None:
                    proc.kill()
                proc.wait(timeout=5)
            except Exception:  # noqa: BLE001
                pass
        self._stdout_q = queue.Queue()

    def stop(self) -> None:
        with self._lock:
            proc = self.proc
            if proc is not None and proc.poll() is None:
                try:
                    if proc.stdin is not None:
                        self._seq += 1
                        proc.stdin.write(json.dumps({"id": self._seq, "cmd": "shutdown"}) + "\n")
                        proc.stdin.flush()
                    proc.wait(timeout=3)
                except Exception:  # noqa: BLE001
                    pass
            self._kill_locked()


class EngineRegistry:
    """Owns the worker processes and implements the tts.* API handlers."""

    def __init__(self, cfg: Dict[str, Any]) -> None:
        self.cfg = cfg
        self.started_at = time.time()
        self.synth_count = 0
        self.fail_count = 0
        self._aliases = config.engine_aliases(cfg)
        self._workers: Dict[str, WorkerProcess] = {
            name: WorkerProcess(name, spec, cfg)
            for name, spec in (cfg.get("engines") or {}).items()
            if isinstance(spec, dict)
        }
        self._counter_lock = threading.Lock()

    # ---------------------------------------------------------------- helpers
    def _resolve_engine(self, raw: Any) -> str:
        if raw is None or str(raw).strip() == "" or str(raw).strip().lower() == "auto":
            name = str(self.cfg.get("default_engine") or "voxcpm2")
        else:
            name = self._aliases.get(str(raw).strip().lower(), "")
        if not name or name not in self._workers:
            raise proto.ProtocolError(
                proto.E_UNKNOWN_ENGINE,
                "unknown engine %r (known: %s)" % (raw, ", ".join(sorted(self._workers))),
            )
        return name

    def _model_complete(self, spec: Dict[str, Any]) -> bool:
        """True when every required model file exists and is non-empty."""
        model_dir = spec.get("model_dir")
        if not model_dir:
            return True
        if not os.path.isdir(model_dir):
            return False
        required = spec.get("required_files") or []
        for rel in required:
            fp = os.path.join(model_dir, str(rel).replace("/", os.sep))
            if not os.path.isfile(fp) or os.path.getsize(fp) <= 0:
                return False
        # A half-downloaded model usually leaves an *.incomplete file behind.
        for base, _dirs, files in os.walk(model_dir):
            for fn in files:
                if fn.lower().endswith((".incomplete", ".part")):
                    return False
        return True

    def _engine_status(self, name: str) -> Dict[str, Any]:
        spec = self.cfg["engines"][name]
        worker = self._workers[name]
        enabled = bool(spec.get("enabled", True))
        python = spec.get("python") or ""
        python_ok = bool(python) and os.path.isfile(python)
        model_ok = self._model_complete(spec)
        running = worker.alive() and bool(worker.info)
        if not enabled:
            status = "disabled"
        elif not python_ok:
            status = "python_missing"
        elif not model_ok:
            status = "model_incomplete"
        elif running:
            status = "ready"
        else:
            status = "stopped"
        return {
            "id": name,
            "title": spec.get("title") or name,
            "upstream": spec.get("upstream") or "",
            "license": spec.get("license") or "",
            "languages": spec.get("languages") or [],
            "device": (worker.info.get("device") if running else spec.get("device")) or "",
            "enabled": enabled,
            "python_ok": python_ok,
            "model_ok": model_ok,
            "running": running,
            "status": status,
            "default_voice": spec.get("default_voice") or "",
            "voice_count": len(spec.get("voices") or []),
            "notes": spec.get("notes") or "",
        }

    # ---------------------------------------------------------------- handlers
    def info(self) -> Dict[str, Any]:
        engines = {name: self._engine_status(name) for name in self._workers}
        ready = [n for n, s in engines.items() if s["status"] == "ready"]
        return {
            "service": "zTTS-VoxCPM2",
            "version": __import__("ttslf").__version__,
            "protocol": proto.PROTOCOL_VERSION,
            "app": self.cfg.get("app"),
            "default_engine": self.cfg.get("default_engine"),
            "engines_total": len(engines),
            "engines_ready": ready,
            "uptime_s": round(time.time() - self.started_at, 1),
            "synth_count": self.synth_count,
            "fail_count": self.fail_count,
            "out_dir": self.cfg.get("out_dir"),
            "python": sys.version.split()[0],
        }

    def health(self) -> Dict[str, Any]:
        data = self.info()
        data["engines"] = {name: self._engine_status(name) for name in self._workers}
        return data

    def list_engines(self) -> Dict[str, Any]:
        rows = [self._engine_status(name) for name in self._workers]
        rows.sort(key=lambda r: (not r["enabled"], r["id"]))
        return {"engines": rows, "default": self.cfg.get("default_engine")}

    def list_voices(self, params: Dict[str, Any]) -> Dict[str, Any]:
        name = self._resolve_engine(params.get("engine"))
        spec = self.cfg["engines"][name]
        voices = spec.get("voices") or []
        if not voices:
            worker = self._workers[name]
            try:
                worker.ensure_started()
                voices = (worker.info.get("voices") or [])
            except Exception:  # noqa: BLE001 - fall through to empty list
                voices = []
        return {
            "engine": name,
            "default": spec.get("default_voice") or "",
            "count": len(voices),
            "voices": voices,
        }

    def synthesize(self, params: Dict[str, Any]) -> Dict[str, Any]:
        name = self._resolve_engine(params.get("engine"))
        spec = self.cfg["engines"][name]
        if not spec.get("enabled", True):
            raise proto.ProtocolError(proto.E_ENGINE_DISABLED, "engine %s is disabled in service.json" % name)

        text = params.get("text")
        if not isinstance(text, str) or not text.strip():
            raise proto.ProtocolError(proto.E_TEXT_EMPTY, "params.text must be a non-empty string")
        text = text.strip()
        max_chars = int(self.cfg.get("max_text_chars") or 2000)
        if len(text) > max_chars:
            raise proto.ProtocolError(
                proto.E_TEXT_TOO_LONG, "text is %d chars, limit is %d" % (len(text), max_chars)
            )

        voice_raw = params.get("voice")
        if voice_raw is None or str(voice_raw).strip() == "":
            voice = str(spec.get("default_voice") or "")
        else:
            voice = str(voice_raw).strip()
        try:
            speed = float(params.get("speed", 1.0))
        except Exception:  # noqa: BLE001
            raise proto.ProtocolError(proto.E_BAD_REQUEST, "params.speed must be a number")
        speed = max(0.5, min(2.0, speed))

        out_dir = self.cfg.get("out_dir") or os.path.join(config.repo_root(), "out")
        os.makedirs(out_dir, exist_ok=True)
        out = params.get("out") or ""
        if not out:
            stamp = time.strftime("%Y%m%d_%H%M%S")
            with self._counter_lock:
                self.synth_count += 1
                n = self.synth_count
            out = os.path.join(out_dir, "tts_%s_%s_%03d.wav" % (name, stamp, n))
        elif not os.path.isabs(out):
            out = os.path.join(out_dir, out)
        out = os.path.abspath(out)
        os.makedirs(os.path.dirname(out), exist_ok=True)

        worker = self._workers[name]
        timeout = float(spec.get("call_timeout_s") or self.cfg.get("worker_call_timeout_s") or 300)
        t0 = time.time()
        try:
            res = worker.call("synth", timeout, text=text, voice=voice, speed=speed, out=out)
        except Exception:
            with self._counter_lock:
                self.fail_count += 1
            raise
        wall_ms = round((time.time() - t0) * 1000.0, 1)
        res = dict(res or {})
        res.setdefault("audio_path", out)
        res["audio_path"] = out
        try:
            res.setdefault("file_bytes", os.path.getsize(out))
        except OSError:
            pass
        res["engine"] = name
        res["voice"] = voice
        res["speed"] = speed
        res["text_chars"] = len(text)
        res["wall_ms"] = wall_ms
        return res

    def ping(self) -> Dict[str, Any]:
        return {"pong": True, "uptime_s": round(time.time() - self.started_at, 1)}

    def shutdown_all(self) -> None:
        for worker in self._workers.values():
            try:
                worker.stop()
            except Exception:  # noqa: BLE001
                pass
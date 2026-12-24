# -*- coding: utf-8 -*-
"""Command line entry point for the zTTS-VoxCPM2 service (App "TTS", endpoint ipc:tts).

    python tts_lf_service.py                 # bind ipc:tts and serve until tts.shutdown
    python tts_lf_service.py --endpoint ipc:tts_dev
    python tts_lf_service.py --info          # print service info JSON and exit
    python tts_lf_service.py --engines       # print engine table JSON and exit
    python tts_lf_service.py --selftest      # synthesize one line in-process and exit
"""

from __future__ import annotations

import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "src")
if SRC not in sys.path:
    sys.path.insert(0, SRC)

DEPLOY = os.path.join(HERE, "deploy")
if os.name == "nt":
    # LingoFuse64.dll / z_ipc_64.dll live in deploy\; add it to the DLL search path.
    try:
        os.add_dll_directory(DEPLOY)
    except Exception:  # noqa: BLE001
        pass
    os.environ["PATH"] = DEPLOY + os.pathsep + os.environ.get("PATH", "")


class _Tee:
    def __init__(self, path):
        os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
        self._fh = open(path, "a", encoding="utf-8", buffering=1)
        self._lock = __import__("threading").Lock()

    def log(self, msg):
        import time

        line = "%s %s" % (time.strftime("%Y-%m-%d %H:%M:%S"), msg)
        with self._lock:
            try:
                print(msg, flush=True)
            except Exception:  # noqa: BLE001
                pass
            try:
                self._fh.write(line + "\n")
                self._fh.flush()
            except Exception:  # noqa: BLE001
                pass


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="tts_lf_service", description="zTTS-VoxCPM2 single-engine text-to-speech service over LingoFuse")
    ap.add_argument("--config", default=None, help="service.json path (default: config/service.json)")
    ap.add_argument("--endpoint", default=None, help="LingoFuse endpoint (default from config: ipc:tts)")
    ap.add_argument("--info", action="store_true", help="print tts.info JSON and exit")
    ap.add_argument("--engines", action="store_true", help="print tts.list_engines JSON and exit")
    ap.add_argument("--selftest", action="store_true", help="synthesize one sentence in-process and exit")
    ap.add_argument("--engine", default=None, help="engine for --selftest")
    ap.add_argument("--text", default=None, help="text for --selftest")
    ap.add_argument("--verbose", action="store_true")
    args = ap.parse_args(argv)

    from ttslf import config
    from ttslf.engine import EngineRegistry

    cfg = config.load_config(args.config)

    if args.info or args.engines or args.selftest:
        reg = EngineRegistry(cfg)
        try:
            if args.info:
                print(json.dumps(reg.info(), ensure_ascii=False, indent=2))
                return 0
            if args.engines:
                print(json.dumps(reg.list_engines(), ensure_ascii=False, indent=2))
                return 0
            params = {
                "engine": args.engine or cfg.get("default_engine"),
                "text": args.text or "Hello, this is the zTTS-VoxCPM2 service self-test synthesis.",
            }
            res = reg.synthesize(params)
            print(json.dumps({"ok": True, "data": res}, ensure_ascii=False, indent=2))
            return 0
        except Exception as exc:  # noqa: BLE001
            print(json.dumps({"ok": False, "error": "%s: %s" % (type(exc).__name__, exc)}, ensure_ascii=False))
            return 1
        finally:
            reg.shutdown_all()

    from ttslf.lfbridge import TTSService

    log_path = os.path.join(cfg.get("log_dir") or os.path.join(HERE, "logs"), "tts_service.log")
    tee = _Tee(log_path)
    registry = EngineRegistry(cfg)
    svc = TTSService(cfg, endpoint=args.endpoint, logger=tee.log, verbose=args.verbose, engine=registry)
    try:
        svc.start()
    except Exception as exc:  # noqa: BLE001
        tee.log("[tts.service] failed to start: %s: %s" % (type(exc).__name__, exc))
        return 2
    try:
        while True:
            import time

            time.sleep(0.5)
    except KeyboardInterrupt:
        svc.stop()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
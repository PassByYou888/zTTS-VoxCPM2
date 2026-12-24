# -*- coding: utf-8 -*-
"""Generic engine worker: newline-delimited JSON over stdin/stdout.

The service spawns ``python -u -m ttslf.workers.worker_main --engine <id>`` in
the engine's own environment.  Protocol lines go to the original stdout fd;
any other output the model libraries print is redirected to stderr (the
service writes that to logs/worker_<id>.log), so a stray ``print`` can never
corrupt the protocol stream.
"""

from __future__ import annotations

import argparse
import importlib
import json
import os
import sys
import time
import traceback


def _send(stream, obj) -> None:
    stream.write(json.dumps(obj, ensure_ascii=False) + "\n")
    stream.flush()


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="ttslf-worker")
    ap.add_argument("--engine", required=True)
    ap.add_argument("--config", default=None)
    args = ap.parse_args(argv)

    # Keep a private handle on the real stdout for protocol lines, then point
    # fd 1 at stderr so prints / tqdm bars from model code land in the log.
    proto_fd = os.dup(1)
    proto_out = os.fdopen(proto_fd, "w", encoding="utf-8", buffering=1)
    try:
        os.dup2(2, 1)
    except Exception:  # noqa: BLE001
        pass
    sys.stdout = sys.stderr

    sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))), "src"))

    from ttslf import config

    try:
        cfg = config.load_config(args.config)
        spec = (cfg.get("engines") or {}).get(args.engine)
        if not isinstance(spec, dict):
            raise KeyError("engine %s is not in service.json" % args.engine)
        adapter_name = spec.get("adapter") or args.engine
        _send(proto_out, {"event": "starting", "engine": args.engine, "adapter": adapter_name})
        mod = importlib.import_module("ttslf.workers." + adapter_name)
        t0 = time.time()
        info = mod.init(spec, cfg) or {}
        info.setdefault("load_s", round(time.time() - t0, 2))
        _send(proto_out, {"event": "ready", "engine": args.engine, "info": info})
    except Exception as exc:  # noqa: BLE001
        _send(
            proto_out,
            {
                "event": "failed",
                "engine": args.engine,
                "error": "%s: %s" % (type(exc).__name__, exc),
                "trace": traceback.format_exc()[-2000:],
            },
        )
        return 1

    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        mid = None
        try:
            msg = json.loads(line)
            mid = msg.get("id")
            cmd = msg.get("cmd")
            if cmd == "synth":
                res = mod.synth(msg)
            elif cmd == "info":
                res = mod.info() if hasattr(mod, "info") else info
            elif cmd == "shutdown":
                _send(proto_out, {"id": mid, "ok": True, "data": {"bye": True}})
                break
            else:
                raise ValueError("unknown cmd: %r" % (cmd,))
            _send(proto_out, {"id": mid, "ok": True, "data": res})
        except Exception as exc:  # noqa: BLE001
            _send(
                proto_out,
                {
                    "id": mid,
                    "ok": False,
                    "error": "%s: %s" % (type(exc).__name__, exc),
                    "trace": traceback.format_exc()[-2000:],
                },
            )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
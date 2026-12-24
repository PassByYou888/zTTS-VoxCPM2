# -*- coding: utf-8 -*-
"""Smoke test: talk to a running zTTS-VoxCPM2 service over LingoFuse (pure Python).

Usage:  python tests/lf_client_smoke.py [endpoint] [engine] [--shutdown-server]
Default leaves the service running (sends tts.bye, then C4.full_cleanup()).
Do NOT ask the service to shut down from this same C4 client unless you accept
that the process may linger in a terminating state once the server is gone.
"""

from __future__ import annotations

import json
import os
import sys
import time

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(HERE, "src"))
if os.name == "nt":
    try:
        os.add_dll_directory(os.path.join(HERE, "deploy"))
    except Exception:  # noqa: BLE001
        pass
    os.environ["PATH"] = os.path.join(HERE, "deploy") + os.pathsep + os.environ.get("PATH", "")

from ttslf import config  # noqa: E402

config.ensure_lingofuse_importable()
from lingofuse import C4  # noqa: E402


def main() -> int:
    endpoint = sys.argv[1] if len(sys.argv) > 1 else "ipc:tts"
    engine = sys.argv[2] if len(sys.argv) > 2 else "voxcpm2"
    shutdown = "--shutdown-server" in sys.argv
    t0 = time.time()
    client = C4("TTS", endpoint, timeout=300000)
    info = client.json_call("tts.info", {})
    print("info ok=%s engine_ready=%s %.2fs" % (info.get("ok"), info.get("data", {}).get("engines_ready"), time.time() - t0))
    eng = client.json_call("tts.list_engines", {})
    print("engines:", [(e["id"], e["status"]) for e in eng.get("data", {}).get("engines", [])])
    voices = client.json_call("tts.list_voices", {"engine": engine})
    print("voices(%s): count=%s default=%s" % (engine, voices.get("data", {}).get("count"), voices.get("data", {}).get("default")))
    r = client.json_call("tts.synthesize", {"engine": engine, "text": "\u4f60\u597d\uff0c\u8fd9\u662f\u901a\u8fc7 LingoFuse \u8c03\u7528\u7684 TTS \u5408\u6210\u6d4b\u8bd5\u3002", "speed": 1.0})
    print(json.dumps(r, ensure_ascii=False)[:800])
    ok = bool(r.get("ok")) and os.path.isfile(r.get("data", {}).get("audio_path", ""))
    print("SMOKE", "PASS" if ok else "FAIL")
    if shutdown:
        # NOTE: asking the service to stop from inside this same C4 client leaves
        # the native IPC reader stuck once the server goes away, so the process
        # only exits cleanly when the service is still up. Kept behind an
        # explicit flag; normal smoke runs leave the server alive and call bye.
        try:
            client.json_call("tts.shutdown", {"reason": "smoke"})
            print("shutdown requested")
        except Exception as exc:  # noqa: BLE001
            print("shutdown call error (expected on teardown):", exc)
    else:
        try:
            client.json_call("tts.bye", {"reason": "smoke"})
        except Exception as exc:  # noqa: BLE001
            print("bye call error:", exc)
    # Stop the LingoFuse event loop and unload the library so its native IPC
    # threads are joined before the process exits.
    try:
        C4.full_cleanup()
    except Exception as exc:  # noqa: BLE001
        print("full_cleanup error:", exc)
    return 0 if ok else 1


if __name__ == "__main__":
    try:
        code = main()
    except Exception as exc:  # noqa: BLE001
        print("SMOKE FAIL:", type(exc).__name__, exc)
        code = 1
    sys.stdout.flush()
    sys.stderr.flush()
    # LingoFuse C4 keeps non-daemon reader threads alive; leave through os._exit
    # so the smoke script never hangs after the work is done.
    os._exit(code)
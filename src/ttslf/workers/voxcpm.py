# -*- coding: utf-8 -*-
"""VoxCPM2 adapter (OpenBMB/VoxCPM, local checkpoint, Apache-2.0).

VoxCPM2 is tokenizer-free and does not use preset speaker ids.  A ``voice``
value containing a style/description cue (for example ``"default"``) is
passed through unchanged; if a local wav path is supplied as ``voice`` it is
used as the cloning prompt reference.
"""

from __future__ import annotations

import json
import os
import sys
import time
import warnings

_state = {}


def init(spec, cfg):
    warnings.filterwarnings("ignore")
    os.environ.setdefault("HF_HUB_OFFLINE", "1")
    repo_dir = spec.get("repo_dir") or ""
    for p in (os.path.join(repo_dir, "src"), repo_dir):
        if p and os.path.isdir(p) and p not in sys.path:
            sys.path.insert(0, p)
    import torch  # noqa: WPS433
    from voxcpm import VoxCPM  # noqa: WPS433

    model_dir = spec.get("model_dir")
    device = str(spec.get("device") or ("cuda" if torch.cuda.is_available() else "cpu"))
    t0 = time.time()
    model = VoxCPM(
        voxcpm_model_path=model_dir,
        zipenhancer_model_path=None,
        enable_denoiser=False,
        optimize=bool(spec.get("optimize", False)),
        device=device,
    )
    sr = int(getattr(model, "sample_rate", 0) or getattr(model.tts_model, "sample_rate", 0) or 48000)
    _state.update(model=model, sr=sr, device=device)
    return {
        "engine": "voxcpm2",
        "backend": "voxcpm.VoxCPM",
        "model": os.path.basename(model_dir),
        "sample_rate": sr,
        "device": device,
        "voices": [{"id": "default", "name": "Default voice (describe a voice in leading parentheses in the text)"}],
        "load_s": round(time.time() - t0, 2),
    }


def synth(q):
    import numpy as np  # noqa: WPS433
    import soundfile as sf  # noqa: WPS433

    model = _state["model"]
    text = str(q["text"])
    speed = float(q.get("speed") or 1.0)
    voice = str(q.get("voice") or "default").strip()
    out = q["out"]
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    kwargs = {}
    if voice and voice != "default":
        if os.path.isfile(voice):
            kwargs["reference_wav_path"] = voice
        elif voice not in ("zh", "en"):
            text = "(%s)%s" % (voice, text)
    t0 = time.time()
    wav = model.generate(text=text, inference_timesteps=int(q.get("steps") or 10), **kwargs)
    arr = np.asarray(wav, dtype=np.float32).reshape(-1)
    sr = int(_state["sr"])
    if abs(speed - 1.0) > 1e-3:
        import librosa  # noqa: WPS433
        arr = librosa.effects.time_stretch(arr, rate=1.0 / speed).astype(np.float32)
    sf.write(out, arr, sr, subtype="PCM_16")
    synth_s = time.time() - t0
    return {
        "sample_rate": sr,
        "duration_s": round(len(arr) / float(sr), 3),
        "channels": 1,
        "synth_s": round(synth_s, 3),
        "rtf": round(synth_s / max(len(arr) / float(sr), 1e-6), 3),
    }
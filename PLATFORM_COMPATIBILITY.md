# zTTS-VoxCPM2 Platform and Compiler Compatibility

## Summary

- Project: VoxCPM2 (OpenBMB, tokenizer-free end-to-end TTS) (Apache-2.0) single-backend TTS service + LingoFuse (App `TTS`, endpoint `ipc:tts`) + Pascal client and CLI demo + standalone model downloader.
- Stacks: Python 3 (service `tts_lf_service.py` / `src/ttslf/`, standard library + `vendor/lingofuse`; control process tested with Python 3.14.7; worker Python 3.11 + PyTorch 2.6.0), Object Pascal (`clients/pascal/` + FPC 3.2.2 demo), PowerShell scripts.
- Levels: L1 runtime verification; L2 compile-time verification; L3 source only; L4 not supported.

## Verified environments (L1)

- **Windows x64 — service:** Python 3.14.7 runs `tts_lf_service.py --engines` (single engine `voxcpm2`, `python_ok=true`, `model_ok=true`) and `--selftest --engine voxcpm2` returning `"ok": true`.
- **Windows x64 — worker (GPU):** Python 3.11 + PyTorch 2.6.0+cu124, `device=cuda`, pinned `requirements/engine-voxcpm2-py311.txt`; self-test returns `ok=true`, output 48000 Hz mono 16-bit PCM WAV. Recorded timings: `source-data/demo/selftest_gpu.json`.
- **Windows x64 — Pascal demo (FPC 3.2.2):** `scripts/build_pascal_demo.ps1` compiles `demos/pascal/_1520_ZTTS_VoxCPM2_CLI/ztTTS_VoxCPM2_demo_cli.lpr` with exit code 0; `_1520_ZTTS_VoxCPM2_CLI.exe --auto` reports `10/10 PASS`, exit 0. Checks: service_ready, client_connect, info, list_engines, list_voices, synth, error_unknown_engine, error_empty_text, workers_ready, service_stopped.
- **Model manifest:** `config/models.json` pins every runtime file's byte size and SHA256; `download_models.py --check` run against a complete data root reports `7 / 7 files complete` (log: `source-data/check_models.log`).

## Not verified or not supported

- Linux, macOS, ARM: not compiled or run. LingoFuse native DLLs and the Z core Pascal units are Windows x64 binaries.
- Delphi compilation/runtime: not verified.
- CPU-only worker execution: not part of the recorded evidence; the CUDA configuration is the verified one.
- No WebUI, no file-batch demo and no native GUI in this repository; only the Pascal CLI demo `1520` is included (matches the zTTS-Kokoro minimal scope).


## Build chain and runtime

- Control process: Python 3.10+ (tested 3.14.7), no third-party packages; `vendor/lingofuse` binds `LingoFuse64.dll`, `z_ipc_64.dll`, `mimalloc64.dll`, `mimalloc-redirect.dll` (copied by `scripts/fetch_runtime.ps1`, never committed).
- Worker: Python 3.11 virtual environment at `%TTS_LAB_ROOT%\envs\voxcpm`, dependencies in `requirements/engine-voxcpm2-py311.txt`; PyTorch 2.6.0 / torchaudio 2.6.0 installed separately from the PyTorch index (cu124 wheel).
- Engine source: vendored under `engines/VoxCPM/`; the worker reads only local files (`HF_HUB_OFFLINE=1`).
- Models: downloaded by `scripts/download_models.py` from ModelScope `PassByYou888/tts-lf-voxcpm2` into `%TTS_LAB_ROOT%\models\...` (paths in `config/models.json`).
- Pascal demo: FPC 3.2.2 (`fpc.exe -Mdelphi`), needs the Z core Pascal units and the LingoFuse Pascal bindings; `scripts/build_pascal_demo.ps1` locates both or accepts `-ZCoreDir` / `-LingoFusePascalDir`.

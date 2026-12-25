# Build and Run (zTTS-VoxCPM2)

> **Z core units are bundled**: the complete Z core Pascal source copy ships in `demos\pascal\zcore`; `-ZCoreDir` / `Z_CORE_DIR` defaults to that folder, so no external Z core path is required.


This page covers preparing a machine, downloading models, installing the worker, running the service and building/verifying the Pascal CLI demo. See `docs/DEPENDENCIES.md` for dependency details, `docs/MODELS.md` for model details and `docs/DEMOS.md` for the demo.

## Verified environment (L1 runtime)

- Operating system: Windows x64.
- Service control process: Python 3.14.7 (standard library + repository `vendor/lingofuse`).
- Worker: Python 3.11 virtual environment, PyTorch 2.6.0 (cu124 wheel), `requirements/engine-voxcpm2-py311.txt`.
- Engine source: vendored in `engines/VoxCPM/`.
- Pascal client and demo: FPC 3.2.2 `x86_64-win64/fpc.exe`.
- Not verified: Linux, macOS, ARM, Delphi.

## First-time setup

1. Choose a data root: set `TTS_LAB_ROOT`; if unset, `<repository>\data` is used. Models go under `%TTS_LAB_ROOT%\models\...` (see `config/models.json`), the worker virtual environment in `%TTS_LAB_ROOT%\envs\voxcpm`, outputs in `%TTS_LAB_ROOT%\out`.
2. Download and verify models:

```powershell
$env:TTS_LAB_ROOT = (Join-Path (Get-Location) 'data')
python scripts\download_models.py --hash
python scripts\download_models.py --check --hash
```

3. Create the worker environment:

```powershell
<Python311>\python.exe -m venv "%TTS_LAB_ROOT%\envs\voxcpm"
& "%TTS_LAB_ROOT%\envs/voxcpm/Scripts/python.exe" -m pip install torch==2.6.0 torchaudio==2.6.0 --index-url https://download.pytorch.org/whl/cu124
& "%TTS_LAB_ROOT%\envs/voxcpm/Scripts/python.exe" -m pip install -r requirements/engine-voxcpm2-py311.txt
```

4. Prepare the LingoFuse native DLLs: `scripts\fetch_runtime.ps1 -Source <directory with the 4 DLLs>` copies `LingoFuse64.dll`, `z_ipc_64.dll`, `mimalloc64.dll`, `mimalloc-redirect.dll` into `deploy\`; the compiled demo needs them beside the executable in `demos\pascal\Binary\`.

## Service self-test and startup

```powershell
python -X utf8 tts_lf_service.py --engines
python -X utf8 tts_lf_service.py --selftest --engine voxcpm2 --text "Hello, this is the zTTS-VoxCPM2 service self-test synthesis."

# Foreground resident service (App TTS, endpoint ipc:tts)
python -X utf8 tts_lf_service.py --endpoint ipc:tts
# Or: powershell -ExecutionPolicy Bypass -File scripts\start_service.ps1 -Foreground
```

- `--engines` must show exactly one engine, `voxcpm2`, with `python_ok=true` and `model_ok=true`.
- `--selftest` returns JSON with `"ok": true` and `audio_path`; the first call includes model loading.

## Build the Pascal demo (FPC 3.2.2)

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build_pascal_demo.ps1
```

> Pascal Make: the `.lpi` project beside the `.lpr` is generated/corrected by `demos\pascal\pmmake.pms`; with `pmmake` on PATH run `pmmake demos\pascal\pmmake.pms --build --mode=Release` (Z core units must be on the global FPC path).

Manual compile:

```powershell
& '<Lazarus>\fpc\3.2.2\bin\x86_64-win64\fpc.exe' -Mdelphi `
  -Fu"<repository>\clients\pascal" `
  -Fu'<core-lib>' `
  -Fu'<lingofuse-root>\pascal' `
  -FU"<repository>\Temp\dcu" `
  -o"<repository>\demos\pascal\Binary\_1520_ZTTS_VoxCPM2_CLI.exe" `
  "<repository>\demos\pascal\_1520_ZTTS_VoxCPM2_CLI\ztTTS_VoxCPM2_demo_cli.lpr"
```

- `<core-lib>` is the directory containing `Z.Core.pas`; `<lingofuse-root>\pascal` contains `lingofuse_import.pas`. The build script locates both automatically or accepts `-ZCoreDir` / `-LingoFusePascalDir` (or `Z_CORE_DIR` / `LINGOFUSE_PASCAL_DIR`).

## Run the Pascal demo (1520)

```powershell
$env:TTS_LAB_ROOT = '<data-root>'
$env:TTS_LF_PYTHON = '<Python310+>\python.exe'
.\demos\pascal\Binary\_1520_ZTTS_VoxCPM2_CLI.exe --auto
.\demos\pascal\Binary\_1520_ZTTS_VoxCPM2_CLI.exe --synth --engine=voxcpm2 --text="Hello, this is the Pascal-to-LingoFuse synthesis test for the zTTS-VoxCPM2 single-backend speech service."
```

- `--auto` starts the service, runs 10 checks and stops it; exit code 0 on `10/10 PASS`.
- Results: `_1520_ZTTS_VoxCPM2_CLI_result.json`, `_1520_ZTTS_VoxCPM2_CLI_run.log`, and `out\pascal_voxcpm2_demo.wav` under the data root.
- The demo locates `tts_lf_service.py` by walking up from the exe or via `TTS_LF_ROOT`; `TTS_LF_PYTHON` selects the control-process Python.

## Recorded evidence (`source-data/demo/`)

- `_1520_ZTTS_VoxCPM2_CLI_result.json`, `_1520_ZTTS_VoxCPM2_CLI_run.log`: Pascal demo result and log.
- `selftest_gpu.json`: service self-test on the CUDA worker.
- `pascal_voxcpm2_demo.wav`: WAV produced by the demo run.
- `check_models.log`, `manifest.json`: model check result and evidence checksums.

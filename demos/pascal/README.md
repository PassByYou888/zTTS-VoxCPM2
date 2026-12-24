# _1520_ZTTS_VoxCPM2_CLI — Pascal Command-Line Demo for zTTS-VoxCPM2

This demo follows the `_1500_TTS_CLI` layout from the author's `TTSPascal_Demo` and was adapted for the single-backend zTTS-VoxCPM2 project:

- Program and output names use `_1520_ZTTS_VoxCPM2_CLI`.
- `info` / `list_engines` assertions require exactly one engine (`>= 1`); `list_voices_voxcpm2`, `synth_voxcpm2` and `workers_ready` check only the `voxcpm2` backend.
- Default engine is `voxcpm2`, the output WAV is `pascal_voxcpm2_demo.wav`, and the default text is a zTTS-VoxCPM2 single-backend test sentence (Chinese).

## Usage

```powershell
$env:TTS_LAB_ROOT = '<data-root>'      # data root that already has models and the venv
$env:TTS_LF_PYTHON = '<Python310+>\python.exe'
.\_1520_ZTTS_VoxCPM2_CLI.exe --auto
.\_1520_ZTTS_VoxCPM2_CLI.exe --synth --engine=voxcpm2 --text="Hello, this is the Pascal-to-LingoFuse synthesis test for the zTTS-VoxCPM2 single-backend speech service."
```

- `--auto` runs 10 checks: `service_ready`, `client_connect`, `info`, `list_engines`, `list_voices_voxcpm2`, `synth_voxcpm2`, `error_unknown_engine`, `error_empty_text`, `workers_ready`, `service_stopped`.
- Results are written beside the exe: `_1520_ZTTS_VoxCPM2_CLI_result.json` and `_1520_ZTTS_VoxCPM2_CLI_run.log`; the WAV goes to the service `out_dir`.
- Verified on Windows x64 with FPC 3.2.2: `RESULT: 10/10 PASS`, exit 0; evidence in `source-data/demo/`.

## Build

See `scripts/build_pascal_demo.ps1` and `docs/BUILD_AND_RUN.md`. Requires FPC 3.2.2, the Z core Pascal units and the LingoFuse Pascal bindings. The four LingoFuse native DLLs must be beside the executable (`scripts/fetch_runtime.ps1` copies them from `deploy/`).

```powershell
powershell -ExecutionPolicy Bypass -File scripts\fetch_runtime.ps1 -Source <lingofuse-root>\Binary
powershell -ExecutionPolicy Bypass -File scripts\build_pascal_demo.ps1
```

The `.lpi` project file is generated and kept in sync by `pmmake` from `demos\pascal\pmmake.pms`.

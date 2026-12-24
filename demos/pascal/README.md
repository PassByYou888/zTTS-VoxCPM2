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

## Lazarus + FPC native GUI demos (8, distinct showcase themes)

Besides the CLI self-test, this repository ships eight standalone Lazarus / FPC (LCL) desktop GUI demos built around the **VoxCPM2 Cinema** theme.

- All eight share one LingoFuse `TTS` / `ipc:tts` endpoint, `TTSGui.Core.pas`, and the same `.lfm` + `.pas` development route, while each has its own palette, gradient header artwork, layout and workflow: 5 core workbenches (Studio / Presets / Batch / Voices / Diag) plus 3 showcase roles for this repository (Story, Teleprompter, ScriptMaker).
- Every form is a complete `.lfm` design file paired with a `.pas` unit holding only event handlers and business logic; `.lfm` and `.pas` are text-edited, then compiled, run, screenshotted and refined without an IDE designer and without batch-creating standard controls at runtime.
- Body text is >= 12pt; each window states brand, purpose and click path at the top; user-visible paths show file names only.
- Sources and Lazarus projects live under `demos\pascal\_<id>_...\`; executables are built into `demos\pascal\Binary\`. Each supports `--auto` (writes `_result.json` / `_run.log`) and `--shot` (`_screen.png`).

- **`_1620_ZTTS_VoxCPM2_Studio`** — Cinema Narration Desk / 电影旁白台: Single-sentence voice workbench Click path: edit text -> pick voice/speed -> [Synthesize & Play] -> [Play] / [Open Folder]. Auto: --auto synthesizes the first sample and writes result/log/screenshot.
- **`_1621_ZTTS_VoxCPM2_Presets`** — Trailer Cards / 预告片场景卡: Scene preset deck Click path: pick preset -> edit copy -> pick voice/speed -> [Generate Local Dub] -> [Play Last] / [Open Folder]. Auto: --auto loads the first scene and generates it.
- **`_1622_ZTTS_VoxCPM2_Batch`** — Feature Queue / 长片旁白队列: Batch reading queue Click path: one line per item -> pick voice/speed -> [Start Batch Synthesis] -> queue/log -> [Play Last] / [Open Folder]. Auto: --auto runs the built-in queue.
- **`_1623_ZTTS_VoxCPM2_Voices`** — Narrator Roster / 旁白演员库: Voice audition room Click path: pick voice -> edit audition sample -> [Preview Selected Voice] -> [Play Last] / [Open Folder]. Auto: --auto auditions the default voice.
- **`_1624_ZTTS_VoxCPM2_Diag`** — Projection Monitor / 放映机监控台: Engine health station Click path: [Run All Checks] -> inspect PASS/FAIL and service info -> optional [Ping]. Auto: --auto runs all 8 checks and screenshots the report.
- **`_1652_ZTTS_VoxCPM2_Story`** — Feature Timeline / 长片分镜时间线: Storyboard sequencer Click path: edit script with [Scene] separators -> [Split Scenes] -> [Render All Scenes] -> review timeline/log. Auto: --auto splits and renders three sample scenes.
- **`_1653_ZTTS_VoxCPM2_Teleprompter`** — Cinema Prompter / 电影提词器: Cue prompter Click path: edit the large prompt -> pick voice/speed -> [Cue & Synthesize] -> [Play Result]. Auto: --auto loads the sample cue and synthesizes it.
- **`_1654_ZTTS_VoxCPM2_ScriptMaker`** — Trailer Writer / 预告片文案台: Script builder Click path: fill four fields -> [Build Script] -> review/edit preview -> [Synthesize Script] -> play. Auto: --auto fills the sample fields and synthesizes the script.

### Run examples

```powershell
$env:TTS_LAB_ROOT = '<data-root>'
$env:TTS_LF_PYTHON = '<Python>\python.exe'
.\demos\pascal\Binary\_1620_ZTTS_VoxCPM2_Studio.exe --auto --shot
.\demos\pascal\Binary\_1621_ZTTS_VoxCPM2_Presets.exe --auto --shot
.\demos\pascal\Binary\_1622_ZTTS_VoxCPM2_Batch.exe --auto --shot
.\demos\pascal\Binary\_1623_ZTTS_VoxCPM2_Voices.exe --auto --shot
.\demos\pascal\Binary\_1624_ZTTS_VoxCPM2_Diag.exe --auto --shot
.\demos\pascal\Binary\_1652_ZTTS_VoxCPM2_Story.exe --auto --shot
.\demos\pascal\Binary\_1653_ZTTS_VoxCPM2_Teleprompter.exe --auto --shot
.\demos\pascal\Binary\_1654_ZTTS_VoxCPM2_ScriptMaker.exe --auto --shot
```

### Build

```powershell
pmmake demos\pascal\pmmake.pms --mode=Release
# or one project:
lazbuild.exe demos\pascal\_1620_ZTTS_VoxCPM2_Studio\_1620_ZTTS_VoxCPM2_Studio.lpi
```

Requires Lazarus 4.8 / FPC 3.2.2, the Z core Pascal units and the LingoFuse Pascal bindings (see `clients\pascal`).

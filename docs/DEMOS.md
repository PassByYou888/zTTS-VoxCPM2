# Demos Overview (1520)

This repository ships one Pascal CLI self-test `1520`. It synthesizes speech through LingoFuse App `TTS` (endpoint `ipc:tts`), plus eight Lazarus + FPC (LCL) desktop GUI demos in the 1600 series (5 core workbenches + 3 showcase roles); all programs exercise the shipped Pascal client units end to end through LingoFuse App `TTS` (endpoint `ipc:tts`).

## Architecture

```mermaid
flowchart LR
  P["Pascal CLI 1520 (_1520_ZTTS_VoxCPM2_CLI.exe)"] -->|"LingoFuse ipc:tts"| S["tts_lf_service.py (App TTS, ipc:tts)"]
  S --> W["worker voxcpm.py"]
  W --> M["engines/VoxCPM/ + local models"]
  M --> O["48000 Hz mono WAV + result JSON / run log"]
```

## 1. Pascal CLI demo (1520)

- Source: `demos/pascal/_1520_ZTTS_VoxCPM2_CLI/ztTTS_VoxCPM2_demo_cli.lpr`
- Executable: `demos/pascal/Binary/_1520_ZTTS_VoxCPM2_CLI.exe` (build first; the four LingoFuse DLLs must sit beside it)
- Purpose: verify the Pascal client units and the service with 10 checks; starts the service, synthesizes a WAV, validates the RIFF/WAVE header, and stops the service.
- Commands:

```powershell
$env:TTS_LAB_ROOT = '<data-root>'
$env:TTS_LF_PYTHON = '<Python310+>\python.exe'
.\demos\pascal\Binary\_1520_ZTTS_VoxCPM2_CLI.exe --auto
.\demos\pascal\Binary\_1520_ZTTS_VoxCPM2_CLI.exe --synth --engine=voxcpm2 --text="Hello, this is the Pascal-to-LingoFuse synthesis test for the zTTS-VoxCPM2 single-backend speech service."
```

- Verified: `RESULT: 10/10 PASS`, exit 0. Exact timings are recorded in `source-data/demo/_1520_ZTTS_VoxCPM2_CLI_result.json` and `_run.log`.
- Detailed guide: `demos/pascal/README.md`.

## Evidence

The CLI evidence is the result JSON, run log and synthesized WAV under `source-data/demo/`. Each GUI demo also supports `--auto --shot`, which writes `_result.json`, `_run.log` into `demos/pascal/Binary/` and a real window screenshot `_screen.png` into its project folder. See `demos/pascal/README.md` for click paths and `demos/pascal/LEDGER.md` for ids.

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

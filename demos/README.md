# Demos

zTTS-VoxCPM2 provides one demo, synthesizing 48000 Hz speech through the LingoFuse `TTS` app (endpoint `ipc:tts`).

- `pascal/_1520_ZTTS_VoxCPM2_CLI/`: Pascal command-line client demo with 10 checks (`--auto`), verifying both the service and the Pascal client. See `pascal/README.md`.
- Evidence of the real run (result JSON, run log, WAV) is in `source-data/demo/`.

There is no WebUI or file-batch demo in this repository: the zTTS series keeps each backend repository minimal (single engine + Pascal client + CLI demo), like zTTS-Kokoro.

For dependency, CPU/GPU, model download and startup details see `docs/DEPENDENCIES.md`, `docs/MODELS.md` and `docs/BUILD_AND_RUN.md`; for demo details see `docs/DEMOS.md`.

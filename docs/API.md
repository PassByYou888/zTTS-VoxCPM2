# zTTS-VoxCPM2 API Reference

The service identity on LingoFuse is fixed: App name `TTS`, default endpoint `ipc:tts`, protocol version 1. All APIs use LingoFuse Call with JSON object requests and responses. The Pascal side corresponds to `clients/pascal/TTS.Client.pas` and `TTS.Protocol.pas`.

## Common envelope

- Success: `{"ok":true,"data":{...}}`
- Failure: `{"ok":false,"error":{"code":"...","message":"..."}}`
- Common error codes: `UNKNOWN_ENGINE`, `TEXT_EMPTY`, `BAD_REQUEST`, `ENGINE_DISABLED`, `WORKER_FAILED`.

## tts.info

- Request: `data:{}`
- Response: `service` (`zTTS-VoxCPM2`), `version`, `protocol`, `app` (`TTS`), `default_engine` (`voxcpm2`), `engines_total` (1), `engines_ready`, `uptime_s`, `synth_count`, `fail_count`, `out_dir`, `python`.

## tts.health

- Request: `data:{}`
- Response: all `tts.info` fields plus an `engines` detail list.

## tts.list_engines

- Response: `{"default":"voxcpm2","engines":[{"id":"voxcpm2","title":"VoxCPM2 (OpenBMB, tokenizer-free end-to-end TTS)","upstream":"https://github.com/OpenBMB/VoxCPM","license":"Apache-2.0","languages":[...],"device":"cuda","enabled":true,"python_ok":true,"model_ok":true,"running":false,"status":"stopped|ready|...","default_voice":"default","voice_count":1,"notes":"..."}]}`.

## tts.list_voices

- Request: `data:{"engine":"voxcpm2"}` (omitting `engine` selects the default engine).
- Response: `{"engine":"voxcpm2","default":"default","count":1,"voices":[{"id":"default","name":"..."}]}`

## tts.synthesize

- Request: `data:{"text":"...","engine":"voxcpm2","voice":"","speed":1.0,"out":"optional absolute WAV path"}`
- `text` must be non-empty (max 2000 chars per call by default); `engine` defaults to `voxcpm2`.
- `voice`: `default` (empty) for the built-in voice, a local WAV path for zero-shot cloning, or a free-text style description (wrapped in parentheses and prepended to the text); `speed` (default 1.0, librosa time-stretch); optional `steps` (default 10).
- Response: `{"ok":true,"engine":"voxcpm2","voice":"...","audio_path":"...wav","sample_rate":48000,"duration_s":...,"channels":1,"synth_s":...,"rtf":...,"file_bytes":...,"text_chars":...,"wall_ms":...}`
- Audio format: mono 16-bit PCM WAV at 48000 Hz (native sample rate).

## tts.ping / tts.bye / tts.shutdown

- `tts.ping`: liveness check.
- `tts.bye`: caller leave registration; does not stop the service.
- `tts.shutdown`: asks the service process to exit (the Pascal `--auto` demo calls it at the end).

## LingoFuse message examples

```json
{"v":1,"seq":7,"data":{"text":"Hello, this is the Pascal-to-LingoFuse synthesis test for the zTTS-VoxCPM2 single-backend speech service.","engine":"voxcpm2","voice":"","speed":1.0}}
```

```json
{"ok":true,"data":{"audio_path":"<data-root>/out/pascal_voxcpm2_demo.wav","engine":"voxcpm2","voice":"default","sample_rate":48000,"duration_s":4.2,"channels":1,"synth_s":3.1,"rtf":0.7,"file_bytes":134000,"text_chars":36,"wall_ms":3100.0}}
```

## Engine configuration (`config/service.json`)

```json
{
  "engines": {
    "voxcpm2": {
      "title": "VoxCPM2 (OpenBMB, tokenizer-free end-to-end TTS)",
      "upstream": "https://github.com/OpenBMB/VoxCPM",
      "license": "Apache-2.0",
      "adapter": "voxcpm",
      "enabled": true,
      "python": "${TTS_LAB_ROOT}/envs/voxcpm/Scripts/python.exe",
      "repo_dir": "${TTS_LAB_ROOT}/repos/VoxCPM",
      "model_dir": "${TTS_LAB_ROOT}/models/voxcpm2",
      "required_files": [
        "model.safetensors",
        "audiovae.pth",
        "config.json",
        "tokenizer.json"
      ],
      "languages": [
        "zh",
        "en"
      ],
      "notes": "Standalone deployment passed service selftest and LingoFuse integration test (2026-12-22)",
      "device": "cuda",
      "default_voice": "default",
      "voices": [
        {
          "id": "default",
          "name": "Default voice"
        }
      ],
      "call_timeout_s": 600
    }
  }
}
```

`tts.list_voices` returns the single `default` voice: VoxCPM2 is tokenizer-free and has no preset speaker ids. For cloning pass a local WAV path in `voice`; for style control start the text with a parenthesised description or pass it as `voice`.

# Model Repository and Download Guide

## 1. Where the models come from

Model weights are **not** in the Git repository. They are downloaded from the author's dedicated ModelScope repository:

- ModelScope repository: https://www.modelscope.cn/models/PassByYou888/tts-lf-voxcpm2
- File URL template: `https://www.modelscope.cn/models/PassByYou888/tts-lf-voxcpm2/resolve/master/<file path>`
- Repository total: 3 groups, 7 runtime files, about 4.6 GB
- Upstream source: https://github.com/OpenBMB/VoxCPM ; license: Apache-2.0

## 2. Model groups in `config/models.json`

### Runtime groups (required)

- ``voxcpm2` — 7 files, 4.6 GB, dest `models/voxcpm2`, ModelScope `PassByYou888/tts-lf-voxcpm2``

### Optional groups (not required by the default configuration)

- `voxcpm-0.5b` — 6 files, 1.5 GB, prefix `voxcpm-0.5b`
- `voxcpm1.5` — 6 files, 1.8 GB, prefix `voxcpm1.5`

- Optional groups are never downloaded by the default command; add `--group <name>` to fetch one. `models.json` remains the single source of truth for their titles, file lists and SHA256 values.

`voxcpm2` is the runtime group (7 files, about 4.6 GB). Optional groups `voxcpm-0.5b` (VoxCPM-0.5B) and `voxcpm1.5` (VoxCPM 1.5) are older generations mirrored for comparison; they are not used by this worker and are not downloaded by default.

## 3. Files in the runtime groups

### `voxcpm2` — VoxCPM2（OpenBMB）

Group total: 7 files, 4.6 GB.

- `audiovae.pth` — 376951122 bytes, SHA256 `94b5d51e107e0507d4acc976cfdadb64edd6fd06d1f751dadbf2fd1594274bf1`
- `config.json` — 4336 bytes, SHA256 `405f0dcd92f7feba6011ed4eac5c8d4f74cba9712f07fd5cfa3063bbdd95402c`
- `model.safetensors` — 4580080592 bytes, SHA256 `f7f964cfa9da23653baec6e6f7750719977ad944ed9f95fe52fe3a620506891d`
- `special_tokens_map.json` — 1632 bytes, SHA256 `068594063e37662c02b21acf42ebb334ef6a74fb810e68a2368f88f08351de76`
- `tokenization_voxcpm2.py` — 2895 bytes, SHA256 `84489ea32b6ee0cae22ed5480cacb6df85c46624c3119be9a2021c3649a12729`
- `tokenizer.json` — 3676772 bytes, SHA256 `f8984687e4a92a3503d521396d454b7d68e9fdaab2a0288eb3536c7c1aa4bc20`
- `tokenizer_config.json` — 5059 bytes, SHA256 `e78a3ebb48a0b9437efd1823b6b726c823da89e49dd8bcc90c02419d9baa772b`


## 4. Download and verify

```powershell
$env:TTS_LAB_ROOT = (Join-Path (Get-Location) 'data')

# Download all groups listed in config/models.json
python scripts\download_models.py --hash

# Check local completeness only (size + SHA256)
python scripts\download_models.py --check --hash

# Only the runtime groups, or one group
python scripts\download_models.py --hash --runtime-only
python scripts\download_models.py --hash --group voxcpm2
```

- Files are written as `<name>.part` and renamed after the size check; interrupted downloads resume when the server supports Range.
- `--hash` verifies SHA256 and removes/re-downloads abnormal files.
- Point an existing data root: `python scripts\download_models.py --dest <data-root> --check --hash`.

## 5. How the service references the models

Engine `voxcpm2` in `config/service.json`:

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

If you move the models, update `TTS_LAB_ROOT` (or those paths) and run `python -X utf8 tts_lf_service.py --engines` to confirm `model_ok=true`.

## 6. Licenses

- `engines/VoxCPM/` source: Apache-2.0 (`LICENSES/VoxCPM-Apache-2.0.txt`); upstream OpenBMB/VoxCPM.
- Weights in the `voxcpm2` and optional groups: Apache-2.0 (OpenBMB/VoxCPM); keep the upstream NOTICE when redistributing.

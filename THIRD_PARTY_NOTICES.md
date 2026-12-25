# Third-Party Notices

Original code and documentation in zTTS-VoxCPM2 (`tts_lf_service.py`, `src/ttslf/`, `clients/pascal/TTS.*.pas`, `demos/pascal/`, `scripts/`, `docs/`) are released under Apache-2.0; see `LICENSE`. The repository was derived from the single-backend (voxcpm2) runtime portion of TTS-LF 0.1.0; the Pascal demo pattern comes from the author's `TTSPascal_Demo` and was adapted to a single backend.

## 1. Third-party source included in the repository

- **VoxCPM2 (OpenBMB, tokenizer-free end-to-end TTS) upstream source `engines/VoxCPM/` (82 files):** from https://github.com/OpenBMB/VoxCPM , license: Apache-2.0. Vendored exactly as shipped in TTS-LF for this engine; the worker imports it from this local tree only (sys.path insert, offline HF lookups). License text: `LICENSES/VoxCPM-Apache-2.0.txt`.
- **LingoFuse Python binding `vendor/lingofuse/`:** MIT license, Copyright (c) 2026 Lao Zhang. Unmodified Python sources so the service can call the LingoFuse native DLLs. License text: `LICENSES/lingofuse-MIT.txt`.
- **LingoFuse Pascal bindings `clients/pascal/lingofuse_import.pas`, `clients/pascal/lingofuse_helper.pas`:** same MIT license and origin.
- **Pascal client units `clients/pascal/TTS.*.pas` and demo `demos/pascal/_1520_ZTTS_VoxCPM2_CLI/ztTTS_VoxCPM2_demo_cli.lpr`:** from TTS-LF / TTSPascal_Demo (Apache-2.0, author), adapted to the single-backend voxcpm2 project (the multi-engine assertions were replaced by 10 single-backend checks; demo number 1520).

## 2. Binaries and models not distributed in the repository

- **LingoFuse native runtime:** `LingoFuse64.dll`, `z_ipc_64.dll`, `mimalloc64.dll`, `mimalloc-redirect.dll`; copy them with `scripts/fetch_runtime.ps1`; never committed. LingoFuse is MIT; mimalloc is MIT (https://github.com/microsoft/mimalloc).
- **Model weights:** `voxcpm2` group (7 files, 4.6 GB) from https://github.com/OpenBMB/VoxCPM (Apache-2.0), mirrored in ModelScope `PassByYou888/tts-lf-voxcpm2`. Optional groups mirrored in the same repository: `voxcpm-0.5b`, `voxcpm1.5`.
- **Default download source:** dedicated ModelScope repository `PassByYou888/tts-lf-voxcpm2` (https://www.modelscope.cn/models/PassByYou888/tts-lf-voxcpm2 ), a collected mirror; no new copyright is claimed over third-party weights. Redistributions must keep the upstream licenses and attribution.
- **Model downloader:** `download_models.py` / `scripts/download_models.py` use only the Python standard library; `config/models.json` records byte size and SHA256 of every file.


## 3. Third-party runtime dependencies (not distributed)

- PyTorch 2.6.0 / torchaudio 2.6.0 (BSD-3-Clause, https://github.com/pytorch/pytorch ) and the packages pinned in `requirements/engine-voxcpm2-py311.txt`; each stays under its own license.
- Python, Lazarus/FPC and the Z core library follow their respective upstream licenses; the complete Z core source copy is bundled in demos\pascal\zcore; this repository does not distribute the FPC compiler.

## 4. Notes

- Review the upstream voxcpm2 license and the model card before commercial use, redistribution, or deployment: VoxCPM code and weights are published under Apache-2.0 by OpenBMB; keep the upstream NOTICE/LICENSE when redistributing the model files or the vendored source.

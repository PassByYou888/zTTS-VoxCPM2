# Dependencies and CPU / GPU Runtime Guide

This page answers which Python packages are required, whether the project runs on CPU and GPU, and how to install everything for zTTS-VoxCPM2.

## 1. Three separate Python environments

zTTS-VoxCPM2 uses three process layers. Keep their dependencies separate.

1. **Control process and tools** (`tts_lf_service.py`, `download_models.py`, `src/ttslf/`)
   - Python standard library + vendored `vendor/lingofuse/` only; Python 3.10+ (tested on Windows x64 with Python 3.14.7).
   - Calls the four native DLLs in `deploy/` (`LingoFuse64.dll`, `z_ipc_64.dll`, `mimalloc64.dll`, `mimalloc-redirect.dll`); obtain them with `scripts/fetch_runtime.ps1`.
2. **VoxCPM2 worker inference environment** (`src/ttslf/workers/voxcpm.py`)
   - Python 3.11 (Windows x64), PyTorch 2.6.0 + torchaudio 2.6.0.
   - Interpreter path: `engines.voxcpm2.python` in `config/service.json`, default `${TTS_LAB_ROOT}/envs/voxcpm/Scripts/python.exe`.
   - Pinned packages: `requirements/engine-voxcpm2-py311.txt` (110 pins; PyTorch/torchaudio are installed separately from the PyTorch wheel index).
3. **Optional HTTP access** (`vendor/lingofuse/bridge.py`, not used by the CLI demo)
   - Needs `flask` and `requests` in the control-process Python: `python -m pip install flask requests`.

## 2. What the worker pins do

`requirements/engine-voxcpm2-py311.txt` is a full freeze of the working worker environment. Main pillars for VoxCPM2:

- PyTorch 2.6.0 / torchaudio 2.6.0 (installed separately, cu124 wheel for the verified configuration).
- VoxCPM runtime helpers from the vendored `engines/VoxCPM/` package (`voxcpm`), `transformers`, `tokenizers`, `einops`.
- `librosa`, `soundfile`, `numpy` for optional time-stretch (`speed`) and WAV writing; `huggingface_hub` for local metadata only (offline mode is forced).

## 3. CPU or GPU?

The worker defaults to `device=cuda`; VoxCPM2 is a tokenizer-free diffusion-style model that is meant to run on an NVIDIA GPU. GPU: install the CUDA wheel (`cu124`) and keep `engines.voxcpm2.device = "cuda"`; the recorded evidence was produced this way. CPU: the worker honors `device = "cpu"` but CPU execution is not verified here and is expected to be much slower. The runtime group is about 4.6 GB; an NVIDIA CUDA-capable GPU was used for the recorded self-test.

## 4. Fresh installation on a new machine

Prerequisites: Windows x64, Python 3.11 for the worker, Python 3.10+ for the control process, Git.

```powershell
cd <repository>
$env:TTS_LAB_ROOT = (Join-Path (Get-Location) 'data')
python scripts\download_models.py --hash

# Worker virtual environment (Python 3.11)
<Python311>\python.exe -m venv "%TTS_LAB_ROOT%\envs\voxcpm"
& "%TTS_LAB_ROOT%\envs/voxcpm/Scripts/python.exe" -m pip install --upgrade pip
& "%TTS_LAB_ROOT%\envs/voxcpm/Scripts/python.exe" -m pip install torch==2.6.0 torchaudio==2.6.0 --index-url https://download.pytorch.org/whl/cu124
& "%TTS_LAB_ROOT%\envs/voxcpm/Scripts/python.exe" -m pip install -r requirements/engine-voxcpm2-py311.txt

python -X utf8 tts_lf_service.py --engines
python -X utf8 tts_lf_service.py --selftest --engine voxcpm2
```

## 5. Troubleshooting

- **`ModuleNotFoundError: No module named 'torch'`** — the worker Python in `config/service.json` lacks the packages; check `engines.voxcpm2.python` and install with that interpreter.
- **`python_ok=false` / `model_ok=false` in `--engines`** — the interpreter path or model directory is wrong; run `python scripts\download_models.py --check --hash`.
- **Missing `deploy\LingoFuse64.dll`** — run `powershell -ExecutionPolicy Bypass -File scripts\fetch_runtime.ps1 -Source <lingofuse-root>\Binary`.
- **Model checksum failure** — `python scripts\download_models.py --check --hash` locates bad files; re-run with `--hash` (add `--force` to redownload).
- **`torch.cuda.is_available()` is False** — CUDA wheel not installed, driver missing, or no NVIDIA GPU; see section 3.


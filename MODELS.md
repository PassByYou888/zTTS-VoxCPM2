# zTTS-VoxCPM2（zTTS 系列（8 个单引擎仓）） 可用大模型（ModelScope PassByYou888）

> 仓库：https://github.com/PassByYou888/zTTS-VoxCPM2 ｜ 更新：2026-12-26 ｜ 适用模型：4 个
>
> 本文件由 Z 系通用大模型库存档同一数据源（zmodels.json）生成。网站存档：https://zpascal.net/models.html ｜ ModelScope 总档案：https://www.modelscope.cn/datasets/PassByYou888/z-model-library-archive

## 怎么用这份清单

- 本项目需要的大模型全部由 PassByYou888 托管在 ModelScope；下面逐个写明「在本项目中的作用」「原始发源地（上游）」「许可」与「下载命令」。
- 每个模型仓根目录的 ARCHIVE.md 是同一份单模型存档；总档案数据集为 PassByYou888/z-model-library-archive。
- 模型是可选后端 / 候选能力，本项目代码不强制绑定某一个模型；默认与候选口径见各条作用说明。

## 模型快速索引

- `moss-tts-nano-100m` — 文字转语音（224.4 MiB）
- `vibevoice-1.5b` — 文字转语音（5.04 GiB）
- `moss-ttsd-v0.5` — 文字转语音（5.82 GiB）
- `step-audio-tts-3b` — 文字转语音（8.63 GiB）

## 模型清单与在本项目中的作用

### 1. MOSS-TTS-Nano-100M 轻量多语语音合成

- ModelScope 仓库：[PassByYou888/moss-tts-nano-100m](https://www.modelscope.cn/models/PassByYou888/moss-tts-nano-100m)
- 在本项目的作用：百 MB 级端侧中文 TTS 引擎候选（CPU 可推理，补轻量档）
- 模型作用（通用）：OpenMOSS 开源的 100M 级轻量 TTS，支持中英等 20 种语言，约 224 MiB，可在 CPU / 低配机做端侧语音合成；补 Z 系“百 MB 级中文 TTS”轻量档缺口。
- 任务类型 / 批次：文字转语音（Text-to-Speech） · 第 4 批 · 12 个文件 · 224.4 MiB
- 原始发源地（上游）：OpenMOSS/MOSS-TTS-Nano-100M — https://www.modelscope.cn/models/OpenMOSS/MOSS-TTS-Nano-100M
- 许可：Apache-2.0（可商用）
- 下载：`modelscope download --model PassByYou888/moss-tts-nano-100m --local_dir ./models/moss-tts-nano-100m`
- 单模型存档：https://www.modelscope.cn/models/PassByYou888/moss-tts-nano-100m ｜ 模型仓 ARCHIVE.md ｜ 总档案 models/moss-tts-nano-100m.md

### 2. VibeVoice-1.5B 长音频多说话人语音合成

- ModelScope 仓库：[PassByYou888/vibevoice-1.5b](https://www.modelscope.cn/models/PassByYou888/vibevoice-1.5b)
- 在本项目的作用：长音频 / 多说话人中文播客 TTS 引擎候选
- 模型作用（通用）：微软开源的 1.5B 长音频多说话人 TTS，支持中英文，可生成播客式长对话与多角色音频，约 5.16 GiB（3 个 safetensors 分片）。
- 任务类型 / 批次：文字转语音（Text-to-Speech） · 第 4 批 · 7 个文件 · 5.04 GiB
- 原始发源地（上游）：microsoft/VibeVoice-1.5B — https://www.modelscope.cn/models/microsoft/VibeVoice-1.5B
- 许可：MIT（可商用）
- 下载：`modelscope download --model PassByYou888/vibevoice-1.5b --local_dir ./models/vibevoice-1.5b`
- 单模型存档：https://www.modelscope.cn/models/PassByYou888/vibevoice-1.5b ｜ 模型仓 ARCHIVE.md ｜ 总档案 models/vibevoice-1.5b.md

### 3. MOSS-TTSD-v0.5 中文双人对话语音合成

- ModelScope 仓库：[PassByYou888/moss-ttsd-v0.5](https://www.modelscope.cn/models/PassByYou888/moss-ttsd-v0.5)
- 在本项目的作用：中文双人播客 / 对谈式 TTS 引擎候选
- 模型作用（通用）：OpenMOSS 基于 Qwen3-1.7B-Base 的中文双人对话 TTS（播客/对谈风格），约 5.9 GiB；同仓附带官方推理所需的 XY_Tokenizer_TTSD_V0_hf 语音分词器（约 2 GiB，置于子目录），一仓即可跑。
- 任务类型 / 批次：文字转语音（Text-to-Speech） · 第 4 批 · 22 个文件 · 5.82 GiB
- 原始发源地（上游）：OpenMOSS/MOSS-TTSD-v0.5 — https://www.modelscope.cn/models/OpenMOSS/MOSS-TTSD-v0.5
- 许可：Apache-2.0（可商用）
- 下载：`modelscope download --model PassByYou888/moss-ttsd-v0.5 --local_dir ./models/moss-ttsd-v0.5`
- 单模型存档：https://www.modelscope.cn/models/PassByYou888/moss-ttsd-v0.5 ｜ 模型仓 ARCHIVE.md ｜ 总档案 models/moss-ttsd-v0.5.md

### 4. Step-Audio-TTS-3B 多语情感 TTS（含 RAP/哼唱）

- ModelScope 仓库：[PassByYou888/step-audio-tts-3b](https://www.modelscope.cn/models/PassByYou888/step-audio-tts-3b)
- 在本项目的作用：单引擎 TTS 新引擎候选（需接入适配）
- 模型作用（通用）：阶跃星辰 3B 专用语音合成模型（约 8.63 GiB）：双码本 LLM-Chat 范式，支持多语言、情感与风格控制、RAP 与哼唱，内含 CosyVoice-300M 声码器等组件；属于 TTS 专用模型而非通用对话大模型。
- 任务类型 / 批次：文字转语音（Text-to-Speech） · 第 5 批 · 22 个文件 · 8.63 GiB
- 原始发源地（上游）：stepfun-ai/Step-Audio-TTS-3B（ModelScope 上游官方 / 镜像仓） — https://www.modelscope.cn/models/stepfun-ai/Step-Audio-TTS-3B
- 许可：Apache-2.0（可商用）
- 下载：`modelscope download --model PassByYou888/step-audio-tts-3b --local_dir ./models/step-audio-tts-3b`
- 单模型存档：https://www.modelscope.cn/models/PassByYou888/step-audio-tts-3b ｜ 模型仓 ARCHIVE.md ｜ 总档案 models/step-audio-tts-3b.md

## 相关链接

- 网站存档（可搜索、按任务与项目筛选）：https://zpascal.net/models.html
- ModelScope 总档案（数据集）：https://www.modelscope.cn/datasets/PassByYou888/z-model-library-archive
- ModelScope 组织主页：https://www.modelscope.cn/organization/PassByYou888

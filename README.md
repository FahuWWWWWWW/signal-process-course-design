# 课程设计：音频去噪与无线电调制/解调仿真（MATLAB）

## 快速开始
- 在 MATLAB 中将本目录设为工作目录。
- 运行 `src/main_simulation.m`（可修改脚本顶部的参数）。
- 结果输出至 `outputs/`，报告草稿位于 `report/`

## 模块
- `denoise_audio.m`：音频去噪（IIR + 频带限制 + 限幅）。
- `mod_am.m`, `demod_am.m`：AM 调制/解调。
- `mod_fm.m`, `demod_fm.m`：FM 调制/解调。
- `mod_psk.m`, `demod_psk.m`：BPSK/QPSK 调制/解调（可选）。
- `radio_channel.m`：AWGN + 多径瑞利衰落。
- `metrics.m`：SNR、THD+N、BER 评估。
- `plots.m`：时域/频域与谱图绘图。

## 目标指标
- SNR ≥ 25 dB
- THD+N ≤ 0.5%
- BER ≤ 3%

## 数据来源
- 默认使用内置示例音频，或将你的 WAV 放到 `inputs/` 并在 `main_simulation.m` 指定路径。

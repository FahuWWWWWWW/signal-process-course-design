% 生成带高频白噪声的音频文件
% 输入: hachimi.wav
% 输出: music1_noisy.wav (含3000Hz以上高频白噪声)

% 读取原始音频文件
[originalAudio, fs] = audioread('inputs/hachimi_ori.wav');

% 确保是单声道
if size(originalAudio, 2) > 1
    originalAudio = mean(originalAudio, 2);
end

% 保留有效频段 (30Hz-2700Hz)
% 设计低通滤波器，截止频率2700Hz
[b_low, a_low] = butter(6, 2700 / (fs / 2), 'low');
% 设计高通滤波器，截止频率30Hz
[b_high, a_high] = butter(6, 30 / (fs / 2), 'high');

% 应用滤波器
filteredAudio = filtfilt(b_high, a_high, originalAudio);
filteredAudio = filtfilt(b_low, a_low, filteredAudio);

% 生成3000Hz以上的高频白噪声
% 创建一个随机噪声信号
noise = randn(size(originalAudio));

% 设计带通滤波器，只保留3000Hz以上的频率
[b_noise, a_noise] = butter(6, [3000 / (fs / 2) 0.95], 'bandpass');

% 应用滤波器到噪声信号
highFreqNoise = filtfilt(b_noise, a_noise, noise);

% 调整噪声幅度，使其听起来明显但不掩盖原信号
% 这里设置为原信号RMS的50%
originalRMS = sqrt(mean(originalAudio .^ 2));
noiseRMS = sqrt(mean(highFreqNoise .^ 2));
scaleFactor = 0.5 * originalRMS / noiseRMS;
highFreqNoise = highFreqNoise * scaleFactor;

% 将噪声添加到过滤后的音频
noisyAudio = filteredAudio + highFreqNoise;

% 归一化输出
noisyAudio = normalize(noisyAudio, 'range') - 0.5;

% 保存结果
audiowrite('inputs/hachimi.wav', noisyAudio, fs);

% 显示信息
fprintf('已生成音乐去噪文件: outputs/hachimi.wav\n');
fprintf('采样率: %d Hz\n', fs);
fprintf('时长: %.2f 秒\n', length(noisyAudio) / fs);

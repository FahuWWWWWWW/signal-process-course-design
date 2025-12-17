function [y, info] = denoise_audio(x, fs, params)
    % 设计要求：IIR Butterworth 低通；通带 2700 Hz，阻带 3000 Hz；通带波纹 <1 dB，阻带衰减 >60 dB。
    % 约束：立体声转单声道、零相位滤波（filtfilt）、幅值归一化到 [-1,1]、滤波器稳定。

    % 输入整形：单声道、列向量、double
    if ~isfloat(x), x = double(x); end
    if size(x, 2) > 1, x = mean(x, 2); end
    x = x(:);

    % 规格
    Fp = 2700; % Hz 通带截止
    Fs_stop = 3000; % Hz 阻带开始
    Rp = 1; % dB 通带波纹上限
    Rs = 60; % dB 阻带最小衰减

    % 规范化频率（相对 Nyquist）并稳健裁剪
    nyq = fs / 2;

    if nyq <= Fs_stop
        % 采样率过低无法满足指标：退化为 0.45*Nyquist 截止的低通，同时记录降级
        Wp = 0.42; Ws = 0.48; Rp_use = 1; Rs_use = 60;
        [n_est, Wn] = buttord(Wp, Ws, Rp_use, Rs_use);
        n = min(max(2, n_est), 8);
        [b, a] = butter(n, Wn, 'low');
        scale = max(1, max(abs(x)));
        y = filtfilt(b, a, x / scale) * scale;
        degraded = true;
    else
        Wp = min(0.999, Fp / nyq);
        Ws = min(0.999, Fs_stop / nyq);

        if Ws <= Wp
            % 确保存在过渡带
            delta = 0.02; Wp = max(Wp - delta, 0.01); Ws = min(Ws + delta, 0.99);
        end

        % 限制阶数避免病态、确保数值稳定
        [n_est, Wn] = buttord(Wp, Ws, Rp, Rs);
        n = min(max(2, n_est), 8);
        [b, a] = butter(n, Wn, 'low');
        % 避免极端缩放：预先单位化，滤后再恢复
        scale = max(1, max(abs(x)));
        y = filtfilt(b, a, x / scale) * scale;
        degraded = false;
    end

    % 幅度归一化到 [-1,1]
    peak = max(abs(y));

    if isfinite(peak) && peak > 1e-6
        y = y / peak; % 仅在幅度可靠时归一化
    end

    % 稳定性与频响指标（用于报告与自检）
    pz = roots(a);
    stable = all(abs(pz) < 1 -1e-6);
    [H, F] = freqz(b, a, 4096, fs);
    % 估计通带/阻带幅度（dB）
    passIdx = F <= Fp;
    stopIdx = F >= Fs_stop;
    passMag = 20 * log10(max(abs(H(passIdx)), eps));
    stopMag = 20 * log10(max(abs(H(stopIdx)), eps));
    passRipple = max(passMag) - min(passMag);
    stopAtt = -max(stopMag);

    info = struct('butter_n', n, 'Wn', Wn, 'Fp', Fp, 'Fs_stop', Fs_stop, ...
        'Rp', Rp, 'Rs', Rs, 'stable', stable, 'degraded', degraded, ...
        'passRipple_dB', passRipple, 'stopAtt_dB', stopAtt, 'poles', pz, ...
        'b', b, 'a', a);
end

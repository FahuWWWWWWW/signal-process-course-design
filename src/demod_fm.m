function y = demod_fm(r, fs, fc)
    % FM 解调：正交下变频 + 反正切鉴频（稳健滤波实现）
    r = r(:);
    t = (0:numel(r) - 1)' / fs;
    loI = cos(2 * pi * fc * t); loQ = -sin(2 * pi * fc * t);
    zI = r .* loI; zQ = r .* loQ;
    % 低通提取基带 I/Q（使用 lowpass 提升数值稳定性）
    lpFc = min(6000, 0.45 * fs); % 上限 6 kHz 或 Nyquist*0.45
    I = lowpass(zI, lpFc, fs, 'Steepness', 0.85);
    Q = lowpass(zQ, lpFc, fs, 'Steepness', 0.85);
    % 反正切相位差分 -> 频偏
    phi = atan2(Q, I);
    dphi = [0; diff(unwrap(phi))] * fs / (2 * pi);
    % 带通抑制直流与高频（加强滤波效果）
    bpLo = 50; bpHi = min(6000, 0.4 * fs);

    if bpLo < bpHi
        y = bandpass(dphi, [bpLo bpHi], fs, 'Steepness', 0.9);
    else
        y = dphi; % 极端采样率下直接输出
    end

    % 归一化与清理
    y(~isfinite(y)) = 0;
    m = max(abs(y)); if m > 0, y = y / m; end
end

function y = demod_am(r, fs, fc)
    % AM 同步解调 + 低通（6 kHz 截止，4阶，零相位）
    r = r(:);
    t = (0:numel(r) - 1)' / fs;
    lo = cos(2 * pi * fc * t);
    z = r .* lo * 2; % 乘法解调
    % 低通恢复基带
    fp = 6000; fn = fs / 2; wc = min(0.95, fp / fn);
    [b, a] = butter(4, wc, 'low');
    y = filtfilt(b, a, z);
    % 更强的去直流和低频噪声
    y = y - mean(y);
    % 应用额外的高通滤波器去除低频噪声
    [bh, ah] = butter(4, 30 / (fs / 2), 'high');
    y = filtfilt(bh, ah, y);
    % 清理非有限值
    y(~isfinite(y)) = 0;
end

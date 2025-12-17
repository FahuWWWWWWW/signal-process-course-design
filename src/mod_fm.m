function s = mod_fm(x, fs, fc)
    % 窄带/宽带 FM 调制（直接积分法）
    x = x(:);
    x = x / max(1e-12, max(abs(x)));
    kf = 2 * pi * 3e3; % 频偏系数（适度减小，降低鉴频噪声）
    phi = cumsum(x) * kf / fs;
    t = (0:numel(x) - 1)' / fs;
    s = cos(2 * pi * fc * t + phi);
end

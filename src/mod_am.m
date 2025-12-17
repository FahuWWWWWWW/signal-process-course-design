function s = mod_am(x, fs, fc)
    % DSB-AM (带载波) 调制
    x = x(:);
    Ac = 1;
    m = 0.2; % 调制度（适中，避免过调制导致失真）
    x_norm = x / max(1e-12, max(abs(x)));
    t = (0:numel(x_norm) - 1)' / fs;
    carrier = cos(2 * pi * fc * t);
    s = Ac * (1 + m * x_norm) .* carrier;
end

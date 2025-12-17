function [s, txBits, conf] = mod_psk(x, fs, fc, mode)
    % 将连续音频量化映射为 BPSK/QPSK 符号流并调制到载波
    arguments
        x(:, 1) double
        fs (1, 1) double
        fc (1, 1) double
        mode (1, :) char = 'BPSK'
    end

    if ~ismember(upper(mode), {'BPSK', 'QPSK'})
        error('Mode must be either ''BPSK'' or ''QPSK''');
    end

    x = x(:);
    Nx = numel(x);
    qbits = 6; % 每采样量化位数（提升重构精度）
    sps = 12; % 每比特采样点（降低符号过稀，提高采样对齐成功率）
    Rb = fs / sps; % 比特率

    % 目标符号数，使输出长度与输入长度对齐
    Lsym = ceil(Nx / sps);

    % 依据 sps 与 qbits 从原始序列整形到低采样率进行量化
    % 目标“采样率”：fs/(sps*qbits)，可通过整数因子 decimate 实现
    decim = sps * qbits; % 整型因子
    x_ds = resample(x, 1, decim); % 抗混叠重采样
    x_ds = x_ds(:);
    % 量化到 qbits 位
    m = max(1e-12, max(abs(x_ds)));
    x_norm = max(min(x_ds / m, 1), -1);
    xq = uint8(round((double((2 ^ qbits) - 1) / 2) * (x_norm + 1))); % 0..(2^qbits-1)
    bits = reshape(de2bi(xq, qbits, 'left-msb').', [], 1);

    % 添加前导序列（preamble）用于定时与相位粗同步
    preamble = repmat([1; 0; 1; 0; 1; 1; 0; 1; 1; 0; 0; 1; 0], 6, 1); % 78 bits，增强相关峰稳健性
    dataCap = max(0, Lsym - numel(preamble));

    if numel(bits) >= dataCap
        dataBits = bits(1:dataCap);
    else
        dataBits = [bits; zeros(dataCap - numel(bits), 1, 'like', bits)];
    end

    txBits = [preamble; dataBits];

    switch upper(mode)
        case 'BPSK'
            symbols = 2 * double(txBits) - 1; % 0->-1,1->+1
            base = zeros(Nx, 1);
            pos = 1:sps:(1 + (numel(symbols) - 1) * sps);
            pos = pos(pos <= Nx);
            base(pos) = symbols(1:numel(pos));
            % 根升余弦整形（FIR 滤波实现）
            rrc = rcosdesign(0.35, 8, sps, 'normal'); % 更长滤波器，抑制带外泄漏
            bb = filter(rrc, 1, base);
            t = (0:numel(bb) - 1)' / fs;
            s = bb .* cos(2 * pi * fc * t);
        case 'QPSK'
            % 确保偶数位数
            if mod(numel(txBits), 2) == 1, txBits = [txBits; 0]; end
            bI = 2 * double(txBits(1:2:end)) - 1;
            bQ = 2 * double(txBits(2:2:end)) - 1;
            baseI = zeros(Nx, 1); baseQ = zeros(Nx, 1);
            pos = 1:sps:(1 + (numel(bI) - 1) * sps); pos = pos(pos <= Nx);
            baseI(pos) = bI(1:numel(pos));
            pos = 1:sps:(1 + (numel(bQ) - 1) * sps); pos = pos(pos <= Nx);
            baseQ(pos) = bQ(1:numel(pos));
            rrc = rcosdesign(0.35, 8, sps, 'normal');
            I = filter(rrc, 1, baseI); Q = filter(rrc, 1, baseQ);
            t = (0:numel(I) - 1)' / fs;
            s = I .* cos(2 * pi * fc * t) - Q .* sin(2 * pi * fc * t);
    end

    conf = struct('Rb', Rb, 'sps', sps, 'rrcSpan', 8, 'rolloff', 0.35, ...
        'qbits', qbits, 'Lbits', Lsym, 'preamble', preamble);
end

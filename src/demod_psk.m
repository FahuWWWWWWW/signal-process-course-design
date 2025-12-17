function [y_hat, rxBits] = demod_psk(r, fs, fc, mode, conf)
    % BPSK/QPSK 解调：正交下变频 + 匹配滤波 + 定时 + 判决 + 逆量化
    r = r(:);
    sps = max(1, round(conf.sps));
    rolloff = conf.rolloff; span = conf.rrcSpan;

    % 正交下变频
    n = (0:numel(r) - 1)'; t = n / fs;
    i0 = r .* cos(2 * pi * fc * t); q0 = -r .* sin(2 * pi * fc * t);

    % 匹配滤波（根升余弦）
    rrc = rcosdesign(rolloff, span, sps, 'normal');
    I = filter(rrc, 1, i0); Q = filter(rrc, 1, q0);

    % 基于前导的定时与极性选择（若提供），以 TX+RX 总群时延为锚点
    gd = floor((numel(rrc) - 1) / 2); % 单个RRC群时延
    gdtot = 2 * gd; % TX+RX 总群时延

    hasPre = isfield(conf, 'preamble') && ~isempty(conf.preamble);

    if hasPre
        pre = conf.preamble(:);
        preSym = 2 * double(pre) - 1; % +1/-1
        Lp = numel(preSym);
        bestScore = -Inf; bestOff = 0; bestPol = 1;

        for off = 0:sps - 1
            idx0 = gdtot + off + 1:sps:gdtot + off + Lp * sps;
            if isempty(idx0) || idx0(end) > numel(I), continue; end
            seg = I(idx0);
            c = sum(seg .* preSym); % 相关得分
            sc = abs(c);

            if sc > bestScore
                bestScore = sc;
                bestOff = off;
                bestPol = sign(c); if bestPol == 0, bestPol = 1; end
            end

        end

        idx = gdtot + bestOff + 1:sps:numel(I);
        idx = idx(idx >= 1 & idx <= numel(I));

        if isempty(idx)
            I_s = []; Q_s = []; rxBits = []; y_hat = zeros(size(r)); return; % 无法定时，安全返回
        else
            I_s = bestPol * I(idx);
            Q_s = bestPol * Q(idx);
        end

    else
        % 无前导：能量准则选取相位
        bestScore = -Inf; bestOff = 0;

        for off = 0:sps - 1
            idx0 = gdtot + off + 1:sps:numel(I);
            if isempty(idx0), continue; end
            sc = mean(abs(I(idx0)));

            if sc > bestScore
                bestScore = sc; bestOff = off;
            end

        end

        idx = gdtot + bestOff + 1:sps:numel(I);
        idx = idx(idx >= 1 & idx <= numel(I));

        if isempty(idx)
            I_s = []; Q_s = []; rxBits = []; y_hat = zeros(size(r)); return;
        else
            I_s = I(idx); Q_s = Q(idx);
        end

    end

    % 判决
    switch upper(mode)
        case 'BPSK'
            rxBits = I_s > 0;
        case 'QPSK'
            rxI = I_s > 0; rxQ = Q_s > 0;
            rxBits = zeros(2 * numel(rxI), 1);
            rxBits(1:2:end) = rxI; rxBits(2:2:end) = rxQ;
        otherwise
            rxBits = [];
    end

    % 逆量化为音频采样（按发送端 qbits）
    qbits = max(1, round(conf.qbits));
    L = floor(numel(rxBits) / qbits) * qbits;

    if L == 0
        y_hat = zeros(size(r)); rxBits = []; return;
    end

    rxBits = rxBits(1:L);
    vals = bi2de(reshape(rxBits, qbits, []).', 'left-msb');
    x_norm = (double(vals) / (2 ^ qbits - 1)) * 2 - 1; % [-1,1]

    % 由下采样采样率重建到 passband 采样率
    dsFs = fs / (sps * qbits);
    y_hat = resample(x_norm, fs, max(1, round(dsFs)));

    % 对齐到接收序列长度，避免主流程后续裁剪越界
    Lr = numel(r);

    if numel(y_hat) < Lr
        y_hat = [y_hat; zeros(Lr - numel(y_hat), 1)];
    elseif numel(y_hat) > Lr
        y_hat = y_hat(1:Lr);
    end

end

function [y, info] = radio_channel(x, fs, ch)
    % 无线电信道：AWGN + 可选瑞利衰落多径（实值脉冲响应，适配AM/FM）
    x = x(:);

    switch lower(ch.model)
        case 'awgn'
            h = 1; y0 = x;
        case 'awgn_fading'
            % 多径瑞利信道（实值）：每径幅度 ~ Rayleigh，带固定时延与平均增益
            delays = round(ch.pathDelays * fs);
            gainsDb = ch.avgPathGains(:).';
            gainsLin = 10 .^ (gainsDb / 20);
            L = max(delays) + 1;
            h = zeros(L, 1);
            % 生成实值瑞利幅度（Rayleigh(sigma=1/sqrt(2))) 并乘平均增益
            for i = 1:numel(delays)
                ray = sqrt(randn ^ 2 + randn ^ 2) / sqrt(2); % Rayleigh 实化
                h(1 + delays(i)) = gainsLin(i) * ray;
            end

            y0 = conv(x, h, 'same');
        otherwise
            error('未知信道模型');
    end

    % 加性白噪声（以接收端目标 SNR 为准）
    sigP = mean(y0 .^ 2) + eps;
    noiseP = sigP / (10 ^ (ch.snrDb / 10));
    noise = sqrt(noiseP) * randn(size(y0)); % 实白噪声

    y = y0 + noise;
    info = struct('h', h, 'snrDb', ch.snrDb);
end

function out = metrics(kind, varargin)
    % 指标计算：SNR、THD+N、BER
    switch lower(kind)
        case 'snr'
            % 稳健 SNR：对齐、幅度配准、去瞬态（屏蔽 NaN/Inf）
            x = varargin{1}(:); y = varargin{2}(:);
            msk = isfinite(x) & isfinite(y);
            x = x(msk); y = y(msk);
            x = x - mean(x); y = y - mean(y);
            L = min(numel(x), numel(y)); x = x(1:L); y = y(1:L);
            maxLag = min(20000, floor(L / 4));
            [c, lags] = xcorr(x, y, maxLag, 'coeff');
            [~, ii] = max(c); lag = lags(ii);

            if lag > 0
                xa = x(1 + lag:end); ya = y(1:numel(xa));
            elseif lag < 0
                ya = y(1 - lag:end); xa = x(1:numel(ya));
            else
                xa = x; ya = y;
            end

            trim = min(2048, floor(numel(xa) / 10));
            xa = xa(1 + trim:end); ya = ya(1 + trim:end);

            if isempty(xa) || isempty(ya) || ~all(isfinite(xa)) || ~all(isfinite(ya))
                out = -Inf; return;
            end

            g = (ya.' * xa) / (ya.' * ya + eps);
            e = xa - g * ya;
            sP = mean(xa .^ 2) + eps; nP = mean(e .^ 2) + eps;
            out = 10 * log10(sP / nP);
        case 'thdn'
            % THD+N（稳健版）：中心窗 + 候选主频集合 + 最小残差选择
            % 在短数据或主频异常时，退化为带通/滑动均值去主分量的噪声比估计，避免 NaN。
            y = varargin{1}; fs = varargin{2};
            f0_hint = [];

            if numel(varargin) >= 3 && ~isempty(varargin{3})
                f0_hint = varargin{3};
            end

            y = y(:);
            L = numel(y);

            if L < 128
                out = NaN; return; % 极短数据无法评估
            end

            % 去除首尾瞬态（中间 60%）
            trim = max(0, min(floor(0.2 * L), floor(L / 4)));
            y = y(1 + trim:L - trim);
            L = numel(y);

            if L < 128
                out = NaN; return;
            end

            y0 = y - mean(y);
            % 频谱主峰候选（忽略直流与<20 Hz 的极低频），并加入前若干强峰候选
            Nfft = 2 ^ nextpow2(min(L, 65536));
            Nfft = max(2048, Nfft); % 更高最小值，提升分辨率
            M = min(L, Nfft);
            w = hann(M);
            seg = y0(1:M) .* w;
            Y = fft(seg, Nfft);
            mag = abs(Y(1:floor(Nfft / 2) + 1));
            faxis = (0:floor(Nfft / 2))' * (fs / Nfft);
            kMin = find(faxis >= 20, 1, 'first');
            if isempty(kMin), kMin = 2; end
            mag(1:kMin) = 0; % 忽略直流与极低频

            % 选择若干候选峰
            [~, ord] = sort(mag, 'descend');
            ord = ord(1:min(8, numel(ord))); % 前 8 个候选
            fcands = faxis(ord);

            if ~isempty(f0_hint) && isfinite(f0_hint) && f0_hint > 0 && f0_hint < fs / 2
                fcands = unique([f0_hint; fcands(:)]);
            end

            % 候选内进行正弦拟合，选择残差最小者
            n = (0:L - 1)';
            bestR = Inf; bestTHDN = NaN;

            for iii = 1:numel(fcands)
                f0 = fcands(iii);
                if ~(f0 > 0 && f0 < fs / 2), continue; end
                A = [sin(2 * pi * f0 * n / fs), cos(2 * pi * f0 * n / fs), ones(L, 1)];
                theta = A \ y0;
                yfit = A * theta;
                e = y0 - yfit;
                r = rms(e) / max(rms(y0), eps);

                if r < bestR
                    bestR = r; bestTHDN = r;
                end

            end

            if isfinite(bestR)
                out = bestTHDN;
            else
                % 退化：去除缓慢变化（滑动均值）后的残差占比，避免 NaN
                wlen = max(64, min(2048, floor(0.02 * fs))); % ~20 ms
                mu = movmean(y0, wlen, 'Endpoints', 'shrink');
                e = y0 - mu;
                out = rms(e) / max(rms(y0), eps);
            end

            % 数值钳制
            out = min(max(out, 0), 1);
        case 'ber'
            tx = varargin{1}; rx = varargin{2};
            L = min(numel(tx), numel(rx));
            if L == 0, out = NaN; return; end
            out = mean(tx(1:L) ~= rx(1:L));
        otherwise
            error('未知指标类型');
    end

end

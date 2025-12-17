function dashboard(results, params, x_ref, fs)
    % 可视化仪表盘：展示去噪前后、调制/信道/解调关键流程
    % results: main_simulation 生成的结构体（各体制）
    % params: 运行参数
    % x_ref: 参考基带（去噪后）
    % fs: 基带采样率

    modes = fieldnames(results);

    n = numel(modes);
    rows = 2 + ceil(n); % 1行参考 + 每体制2行（压缩为1.5倍格）；简单保证足够格子
    cols = 3;
    figure('Color', 'w', 'Position', [50 50 1400 350 + 250 * n]);
    tiledlayout(rows, cols, 'TileSpacing', 'compact', 'Padding', 'compact');

    % 1 行：参考基带
    nexttile; plot((0:numel(x_ref) - 1) / fs, x_ref, 'k'); grid on;
    title('参考基带（去噪后）'); xlabel('Time/s'); ylabel('Amp');

    nexttile([1 2]);
    Nfft = 4096; [S, F, T, P] = spectrogram(x_ref, hann(512), 384, Nfft, fs, 'yaxis');
    surf(T, F, 10 * log10(P + eps), 'edgecolor', 'none'); axis tight; view(0, 90);
    colormap turbo; colorbar; ylim([0 10e3]); title('参考基带谱图 (dB)'); xlabel('Time/s'); ylabel('Hz');

    % 后续行：各体制
    for i = 1:numel(modes)
        m = modes{i}; y_rec = results.(m).y_rec;
        snrDb = results.(m).snrDb; thdn = results.(m).thdn; ber = results.(m).ber;

        if isfield(results.(m), 'ber_pcm') && ~isnan(results.(m).ber_pcm)
            ber_pcm = results.(m).ber_pcm;
        else
            ber_pcm = NaN;
        end

        % RAW 指标（若存在）
        snrDb_raw = NaN; if isfield(results.(m), 'snrDb_raw'), snrDb_raw = results.(m).snrDb_raw; end
        thdn_raw = NaN; if isfield(results.(m), 'thdn_raw'), thdn_raw = results.(m).thdn_raw; end
        ber_pcm_raw = NaN; if isfield(results.(m), 'ber_pcm_raw'), ber_pcm_raw = results.(m).ber_pcm_raw; end

        % 时域对比
        nexttile; hold on;
        t = (0:numel(y_rec) - 1) / fs; nr = min(numel(t), fs * 3); % 仅显示前3秒
        plot(t(1:nr), x_ref(1:nr), 'k', 'DisplayName', 'ref');
        plot(t(1:nr), y_rec(1:nr), 'r', 'DisplayName', sprintf('%s rec', m));
        grid on; legend('show'); xlabel('Time/s'); ylabel('Amp');
        ttl_ber = fmtBer(ber);

        if ~isnan(ber_pcm) && ~strcmpi(m, 'BPSK')
            ttl_ber = [ttl_ber, sprintf(' (PCM %s)', fmtBer(ber_pcm))];
        end

        title(sprintf('%s 时域 (SNR=%.1f dB, THD+N=%.2f%%, BER=%s)', m, snrDb, 100 * thdn, ttl_ber));

        % 频谱
        nexttile;
        [S, F, ~, P] = spectrogram(y_rec, hann(512), 384, Nfft, fs, 'yaxis');
        surf(T, F, 10 * log10(P + eps), 'edgecolor', 'none'); axis tight; view(0, 90);
        colormap turbo; ylim([0 10e3]); title(sprintf('%s 谱图', m)); xlabel('Time/s'); ylabel('Hz');

        % 指标条（RAW 与 LP 并列显示）
        nexttile; axis off;
        txt = {sprintf('RAW  SNR: %.1f dB', snrDb_raw), ...
                   sprintf('RAW  THD+N: %.2f%%', 100 * thdn_raw), ...
                   sprintf('RAW  BER(PCM): %s', fmtBer(ber_pcm_raw)), ...
                   sprintf('LP   SNR: %.1f dB (>=25)', snrDb), ...
                   sprintf('LP   THD+N: %.2f%% (<=0.5%%)', 100 * thdn), ...
                   sprintf('LP   BER: %s (<=3%%)', fmtBer(ber))};

        if ~isnan(ber_pcm) && ~strcmpi(m, 'BPSK')
            txt{end + 1} = sprintf('LP   BER(PCM): %s', fmtBer(ber_pcm)); %#ok<AGROW>
        end

        text(0, 0.9, txt, 'FontName', 'Consolas', 'FontSize', 12, 'VerticalAlignment', 'top');
    end

end

function s = fmtBer(ber)

    if isnan(ber)
        s = 'N/A';
    else
        s = sprintf('%.3f%%', 100 * ber);
    end

end

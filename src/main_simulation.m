%% 主仿真脚本：音频去噪 + 无线电调制/解调 + 性能评估
% 说明：可在本脚本顶部调整参数后直接运行。
% 依赖函数：见本目录其他 .m 文件。

clear; clc; close all;
addpath(genpath(fileparts(mfilename('fullpath'))));
projRoot = fileparts(fileparts(mfilename('fullpath')));
outputDir = fullfile(projRoot, 'outputs'); if ~exist(outputDir, 'dir'), mkdir(outputDir); end
inputDir = fullfile(projRoot, 'inputs'); if ~exist(inputDir, 'dir'), mkdir(inputDir); end

%% -------------------- 参数区（可修改） --------------------
params = struct();
% 数据源
params.inputWav = fullfile(inputDir, 'hachimi.wav'); % 留空则用内置示例，或指定如 fullfile(inputDir,'your.wav')
params.targetFs = 44100; % 音频基带采样率
params.durationSec = 10; % 若使用示例，截取时长

% 去噪/IIR 频带限制
params.hpCut = 80; % Hz，高通截止（去直流与低频噪）
params.lpCut = 8000; % Hz，低通截止（语音/音乐上限，按数据而定）
params.iirOrder = 6; % 巴特沃斯阶数
params.limiterThresh = 0.999; % 限幅更宽松，避免引入谐波

% 调制体制（从 {'AM','FM','BPSK'} 里选，或多选对比）
params.modes = {'AM', 'FM', 'BPSK'}; % 如需先调通，可改为 {'AM', 'FM'}

% 载波与升采样
params.fc = 100e3; % 载波频率（无线电中频/射频仿真）
params.osr = 8; % 上采样倍数（相对 baseband Fs）

% 信道
params.channel.model = 'awgn'; % 首先在 AWGN 下验证达标
params.channel.snrDb = 40; % 提升信噪比以满足指标（基线 35~40 dB）
params.channel.maxDoppler = 20; % Hz，瑞利多径多普勒
params.channel.pathDelays = [0 1e-4 3e-4]; % s
params.channel.avgPathGains = [0 -3 -6]; % dB

% 评估与绘图
params.metricsEnable = true;
params.saveFigures = true;

% 基于输入文件名设置输出前缀（空则用 'synth'）
if isempty(params.inputWav)
    baseTag = 'synth';
else
    [~, baseTag, ~] = fileparts(params.inputWav);
end

%% -------------------- 读入或生成音频 --------------------
if isempty(params.inputWav)
    % 单音示例（便于 THD+N 评估）；如需音乐请改回多正弦
    fs = params.targetFs; t = (0:1 / fs:params.durationSec - 1 / fs).';
    x = 0.6 * sin(2 * pi * 1000 * t);
    % 渐入/渐出（稳健整数索引与长度对齐）
    Lx = numel(x);
    rampN = min(round(0.05 * fs), floor(Lx / 2));

    if rampN > 0
        w = hann(2 * rampN);
        wpad = [w(1:rampN); ones(Lx - 2 * rampN, 1); w(rampN + 1:end)];
    else
        wpad = ones(Lx, 1);
    end

    x = x .* wpad;
else
    [x, fs0] = audioread(params.inputWav);
    if size(x, 2) > 1, x = mean(x, 2); end

    if fs0 ~= params.targetFs
        x = resample(x, params.targetFs, fs0);
    end

    fs = params.targetFs;

    if length(x) > fs * params.durationSec
        x = x(1:fs * params.durationSec);
    end

end

%% -------------------- 去噪（IIR + 频带限制 + 限幅） --------------------
[x_deno, denoiseInfo] = denoise_audio(x, fs, params);

% 参考主频（用于快速自检，可在调试期打印一次）
try
    f0_ref_dbg = local_peak_freq(x_deno, fs);
    thdn_ref_dbg = metrics('thdn', x_deno, fs, 1000);
    fprintf('DBG REF : RMS=%.3g, Peak=%.3g, f0~%.1f Hz, THDN_ref=%.3f%%\n', rms(x_deno), max(abs(x_deno)), f0_ref_dbg, 100 * thdn_ref_dbg);
catch
end

%% -------------------- 升采样到中频采样率 --------------------
fsIf = fs * params.osr;
yIf = resample(x_deno, params.osr, 1);

%% -------------------- 多体制调制/解调与评估 --------------------
results = struct();

for k = 1:numel(params.modes)
    mode = upper(params.modes{k});

    switch mode
        case 'AM'
            [s_tx] = mod_am(yIf, fsIf, params.fc);
        case 'FM'
            [s_tx] = mod_fm(yIf, fsIf, params.fc);
        case 'BPSK'
            % 将音频量化成比特流后 BPSK
            [s_tx, txBits, bpskConf] = mod_psk(yIf, fsIf, params.fc, 'BPSK');
        otherwise
            error('不支持的模式: %s', mode);
    end

    % 信道
    [r_rx, chInfo] = radio_channel(s_tx, fsIf, params.channel);

    % 解调
    switch mode
        case 'AM'
            y_hat = demod_am(r_rx, fsIf, params.fc);
            rxBits = []; bpskConf = [];
        case 'FM'
            y_hat = demod_fm(r_rx, fsIf, params.fc);
            rxBits = []; bpskConf = [];
        case 'BPSK'
            [y_hat, rxBits] = demod_psk(r_rx, fsIf, params.fc, 'BPSK', bpskConf);
        otherwise
            y_hat = []; rxBits = [];
    end

    % 降采样回音频基带，并安全对齐长度
    y_rec = resample(y_hat, 1, params.osr);
    Lref = length(x_deno); Lr = numel(y_rec);

    if Lr < Lref
        y_rec = [y_rec; zeros(Lref - Lr, 1)];
    elseif Lr > Lref
        y_rec = y_rec(1:Lref);
    end

    % 指标
    if params.metricsEnable
        % 原始指标（RAW）：与当前实现等价
        snr_raw = metrics('snr', x_deno, y_rec);
        thdn_raw = metrics('thdn', y_rec, fs);

        if strcmpi(mode, 'BPSK')
            ber_dig = metrics('ber', txBits, rxBits);
        else
            ber_dig = NaN;
        end

        % 统一 PCM-BER（RAW）
        qbits_pcm = 6;
        scaleRef = max(1e-12, max(abs(x_deno)));
        txBitsPCM = pcm_to_bits(x_deno, qbits_pcm, scaleRef);
        rxBitsPCM = pcm_to_bits(y_rec, qbits_pcm, scaleRef);
        ber_pcm_raw = metrics('ber', txBitsPCM, rxBitsPCM);

        % LP 指标：参考与恢复都再通过同一 IIR 低通（带宽对齐），作为“主指标”
        try
            bLP = denoiseInfo.b; aLP = denoiseInfo.a;
            y_ref_lp = filtfilt(bLP, aLP, x_deno);
            y_rec_lp = filtfilt(bLP, aLP, y_rec);
            snr_lp = metrics('snr', y_ref_lp, y_rec_lp);
            thdn_lp = metrics('thdn', y_rec_lp, fs);
            scaleRefLP = max(1e-12, max(abs(y_ref_lp)));
            txBitsPCM_lp = pcm_to_bits(y_ref_lp, qbits_pcm, scaleRefLP);
            rxBitsPCM_lp = pcm_to_bits(y_rec_lp, qbits_pcm, scaleRefLP);
            ber_pcm_lp = metrics('ber', txBitsPCM_lp, rxBitsPCM_lp);
        catch
            snr_lp = NaN; thdn_lp = NaN; ber_pcm_lp = NaN; y_ref_lp = []; y_rec_lp = [];
        end

    else
        snr_raw = NaN; thdn_raw = NaN; ber_dig = NaN; ber_pcm_raw = NaN;
        snr_lp = NaN; thdn_lp = NaN; ber_pcm_lp = NaN; y_ref_lp = []; y_rec_lp = [];
    end

    % 轻量调试：幅度与主频/相关性自检（不改变任何参数）
    try
        refRMS = rms(x_deno);
        recRMS = rms(y_rec);
        recPeak = max(abs(y_rec));
        f0_est = local_peak_freq(y_rec, fs);
        % 互相关峰值（粗略相似度）
        maxLag = min(20000, floor(numel(y_rec) / 4));
        [cdbg, ~] = xcorr(x_deno - mean(x_deno), y_rec - mean(y_rec), maxLag, 'coeff');
        corrpk = max(cdbg);
        fprintf('DBG %-4s: RMSref=%.3g, RMSrec=%.3g, Peak=%.3g, f0~%.1f Hz, corr=%.3f\n', ...
            mode, refRMS, recRMS, recPeak, f0_est, corrpk);
    catch
        % 忽略调试错误
    end

    % 保存
    results.(mode).tx = s_tx; %#ok<*STRNU>
    results.(mode).rx = r_rx;
    results.(mode).y_rec = y_rec;
    % 保存 RAW/LP 双轨指标（LP 作为主指标）
    results.(mode).snrDb_raw = snr_raw;
    results.(mode).thdn_raw = thdn_raw;
    results.(mode).ber_pcm_raw = ber_pcm_raw;
    results.(mode).snrDb = snr_lp;
    results.(mode).thdn = thdn_lp; % in fraction, not %
    results.(mode).ber_pcm = ber_pcm_lp; % LP 路的 PCM-BER

    if strcmpi(mode, 'BPSK')
        results.(mode).ber = ber_dig; % 数字链路 BER 仍为主
    else
        results.(mode).ber = ber_pcm_lp; % 模拟链路用 LP 的 PCM-BER
    end

    results.(mode).chInfo = chInfo;
end

%% -------------------- 可视化与音频输出 --------------------
modeList = fieldnames(results);

for i = 1:numel(modeList)
    m = modeList{i};
    y_rec = results.(m).y_rec;

    plots.time_spec(x_deno, fs, fullfile(outputDir, sprintf('%s_tx_baseband', m)), params.saveFigures, '原始/去噪基带(参考)');
    plots.time_spec(y_rec, fs, fullfile(outputDir, sprintf('%s_rx_baseband', m)), params.saveFigures, sprintf('%s 解调后基带', m));

    % 追加：对参考与解调后音频再过一次相同 IIR 低通，并导出音频（文件名前缀改为 ref_<baseTag>_* / recovered_<baseTag>_*）
    try
        b = denoiseInfo.b; a = denoiseInfo.a;
        y_ref_lp = filtfilt(b, a, x_deno);
        y_rec_lp = filtfilt(b, a, y_rec);
        results.(m).y_ref_lp = y_ref_lp;
        results.(m).y_rec_lp = y_rec_lp;
        audiowrite(fullfile(outputDir, sprintf('ref_%s_%s.wav', baseTag, m)), normalize(y_ref_lp, 'range') - 0.5, fs);
        audiowrite(fullfile(outputDir, sprintf('recovered_%s_%s.wav', baseTag, m)), normalize(y_rec_lp, 'range') - 0.5, fs);
    catch ME
        warning('追加低通失败(%s): %s', m, ME.message);
    end

    % 避免 NaN 打印与不合理比例
    snrOut = results.(m).snrDb; if ~isfinite(snrOut), snrOut = -Inf; end
    thdOut = results.(m).thdn; if ~isfinite(thdOut), thdOut = NaN; end
    ber_print = formatBer(results.(m).ber);

    if isfield(results.(m), 'ber_pcm') && ~isnan(results.(m).ber_pcm) && ~strcmpi(m, 'BPSK')
        ber_print = sprintf('%s (PCM %s)', ber_print, formatBer(results.(m).ber_pcm));
    end

    % 若存在 LP 指标则并行打印 RAW 与 LP，否则打印 RAW
    snr_raw = getfield(results.(m), 'snrDb_raw');
    thd_raw = getfield(results.(m), 'thdn_raw');
    ber_pcm_raw = getfield(results.(m), 'ber_pcm_raw');

    if isfield(results.(m), 'snrDb') && isfield(results.(m), 'thdn')
        snr_lp = results.(m).snrDb; thd_lp = results.(m).thdn;
        ber_lp = getfield(results.(m), 'ber_pcm');
        fprintf('%s 评估: RAW SNR=%.2f dB, THD+N=%.3f%%, BER(PCM)=%s | LP SNR=%.2f dB, THD+N=%.3f%%, BER=%s\n', ...
            m, snr_raw, 100 * thd_raw, formatBer(ber_pcm_raw), snr_lp, 100 * thd_lp, formatBer(ber_lp));
    else
        fprintf('%s 评估: SNR=%.2f dB, THD+N=%.3f%%, BER=%s\n', m, snrOut, 100 * thdOut, ber_print);
    end

    audiowrite(fullfile(outputDir, sprintf('recovered_%s.wav', m)), normalize(y_rec, 'range') - 0.5, fs);
end

save(fullfile(outputDir, 'results.mat'), 'results', 'params', 'denoiseInfo');

%% -------------------- 目标门限检查 --------------------
fld = fieldnames(results);

for i = 1:numel(fld)
    m = fld{i}; R = results.(m);
    isBPSK = strcmpi(m, 'BPSK');
    % 适用性：SNR 对所有适用；THD+N 对模拟链路更具代表性；
    % BER 现在对所有模式都有含义（BPSK 为数字 BER，AM/FM 为 PCM-BER）
    snr_app = true; thd_app = ~isBPSK; ber_app = true;
    % 阈值判定
    pass_snr = isfinite(R.snrDb) && (R.snrDb >= 25);
    pass_thd = isfinite(R.thdn) && ((100 * R.thdn) <= 0.5);
    pass_ber = (~isnan(R.ber)) && (R.ber <= 0.03);
    % 转为统一的字符串：'1' / '0' / 'NA'
    snr_str = ternStr(snr_app, pass_snr);
    thd_str = ternStr(thd_app, pass_thd);
    ber_str = ternStr(ber_app, pass_ber);
    fprintf('模式 %s: SNR(%s) THD+N(%s) BER(%s)\n', m, snr_str, thd_str, ber_str);
end

function s = formatBer(ber)

    if isnan(ber)
        s = 'N/A';
    else

        if ~isfinite(ber)
            s = 'N/A';
        else
            s = sprintf('%.4f', ber);
        end

    end

end

function s = ternStr(app, pass)

    if ~app
        s = 'NA';
    else
        s = char('0' + logical(pass)); % '1' 或 '0'
    end

end

%% -------------------- 可视化仪表盘 --------------------
try
    dashboard(results, params, x_deno, fs);

    if params.saveFigures
        exportgraphics(gcf, fullfile(outputDir, 'dashboard.png'), 'Resolution', 150);
        close(gcf);
    end

catch ME
    warning(ME.identifier, 'Dashboard 绘制失败: %s', ME.message);
end

%% -------------------- 滤波效果与去噪系数汇总图 --------------------
try
    plot_filter_summary(results, denoiseInfo, x_deno, fs, outputDir, baseTag);

    if params.saveFigures
        exportgraphics(gcf, fullfile(outputDir, sprintf('filter_summary_%s.png', baseTag)), 'Resolution', 150);
        close(gcf);
    end

catch ME
    warning(ME.identifier, 'Filter Summary 绘制失败: %s', ME.message);
end

%% -------------------- 导出 CSV 指标（RAW/LP） --------------------
try
    export_metrics_csv(results, outputDir, baseTag);
catch ME
    warning(ME.identifier, 'CSV 导出失败: %s', ME.message);
end

function f0 = local_peak_freq(y, fs)
    % 估计主频：用于单频场景快速自检
    y = y(:) - mean(y);
    L = numel(y);
    if L < 256, f0 = NaN; return; end
    N = min(16384, 2 ^ nextpow2(min(L, 200000)));
    w = hann(min(L, N));
    seg = y(1:numel(w));
    Y = fft(seg .* w, N);
    mag = abs(Y(1:floor(N / 2) + 1));
    kmin = max(2, floor(20 * N / fs));
    mag(1:kmin) = 0; % 忽略直流与极低频
    [~, k] = max(mag);
    f0 = (k - 1) * fs / N;
end

function plot_filter_summary(results, denoiseInfo, x_ref, fs, outDir, baseTag)
    % 在一张图中汇总三类音频的滤波效果与去噪系数：
    %   1) ref_<baseTag>_* : x_ref 与其 LP 版本
    %   2) recovered_* 与 recovered_<baseTag>_* : y_rec 与其 LP 版本
    %   3) 文本/数值：RAW 与 LP 指标对比 + 滤波器参数

    modes = fieldnames(results);
    nm = numel(modes);
    cols = 3;
    vis = 'on';
    figure('Color', 'w', 'Visible', vis, 'Position', [60 60 1400 max(420, 320 + 220 * nm)]);
    tl = tiledlayout(nm + 1, cols, 'TileSpacing', 'compact', 'Padding', 'compact');

    % 顶行：滤波器频响（跨三列）
    nexttile(tl, [1 3]);

    try
        b = denoiseInfo.b; a = denoiseInfo.a;
        [H, F] = freqz(b, a, 4096, fs);
        mag = 20 * log10(abs(H) + eps);
        plot(F, mag, 'LineWidth', 1.2); grid on; xlim([0 fs / 2]);
        ylim([-100 5]);
        hold on;
        Fp = getfield_safe(denoiseInfo, 'Fp', 2700);
        Fs_stop = getfield_safe(denoiseInfo, 'Fs_stop', 3000);
        xline(Fp, '--g', 'Fp', 'LabelVerticalAlignment', 'bottom');
        xline(Fs_stop, '--r', 'Fs', 'LabelVerticalAlignment', 'bottom');
        nf = getfield_safe(denoiseInfo, 'butter_n', NaN);
        passRipple = getfield_safe(denoiseInfo, 'passRipple_dB', NaN);
        stopAtt = getfield_safe(denoiseInfo, 'stopAtt_dB', NaN);
        stable = getfield_safe(denoiseInfo, 'stable', true);
        degraded = getfield_safe(denoiseInfo, 'degraded', false);
        ttl = sprintf('Butterworth LP | n=%g | ripple=%.2f dB | stop≥%.1f dB | stable=%d | degraded=%d', ...
            nf, passRipple, stopAtt, stable, degraded);
        title(ttl);
        xlabel('Frequency / Hz'); ylabel('Magnitude / dB');
    catch ME
        title(sprintf('频响绘制失败: %s', ME.message));
    end

    for i = 1:nm
        m = modes{i};
        % 数据准备（容错）
        y_rec = results.(m).y_rec;
        y_ref_lp = getfield_safe(results.(m), 'y_ref_lp', filtfilt_safe(denoiseInfo, x_ref)); %#ok<GFLD>
        y_rec_lp = getfield_safe(results.(m), 'y_rec_lp', filtfilt_safe(denoiseInfo, y_rec)); %#ok<GFLD>

        % 时间窗
        Nwin = min(numel(x_ref), fs * 2);
        t = (0:Nwin - 1)' / fs;

        % (1) 参考：x_ref VS ref_lp
        nexttile(tl); hold on;
        plot(t, x_ref(1:Nwin), 'k', 'DisplayName', 'ref');
        plot(t, y_ref_lp(1:Nwin), 'b', 'DisplayName', sprintf('ref-%s LP', baseTag));
        grid on; xlabel('Time/s'); ylabel('Amp');
        title(sprintf('%s: 参考(原/LP)', m)); legend('show');

        % (2) 恢复：rec VS rec_lp
        nexttile(tl); hold on;
        plot(t, y_rec(1:min(Nwin, numel(y_rec))), 'r', 'DisplayName', 'rec');
        plot(t, y_rec_lp(1:min(Nwin, numel(y_rec_lp))), 'b', 'DisplayName', sprintf('rec-%s LP', baseTag));
        grid on; xlabel('Time/s'); ylabel('Amp');
        title(sprintf('%s: 恢复(原/LP)', m)); legend('show');

        % (3) 指标与去噪系数
        nexttile(tl); axis off;
        snr_raw = getfield_safe(results.(m), 'snrDb_raw', NaN);
        thd_raw = getfield_safe(results.(m), 'thdn_raw', NaN);
        ber_pcm_raw = getfield_safe(results.(m), 'ber_pcm_raw', NaN);
        snr_lp = getfield_safe(results.(m), 'snrDb', NaN);
        thd_lp = getfield_safe(results.(m), 'thdn', NaN);
        ber_pcm_lp = getfield_safe(results.(m), 'ber_pcm', NaN);
        ber_dig = NaN; if strcmpi(m, 'BPSK'), ber_dig = getfield_safe(results.(m), 'ber', NaN); end

        txt = {
               sprintf('RAW  SNR: %6.2f dB', snr_raw), ...
                   sprintf('RAW  THD+N: %6.3f %%', 100 * thd_raw), ...
                   sprintf('RAW  BER(PCM): %s', safe_fmt_ber(ber_pcm_raw)), ...
                   sprintf('LP   SNR: %6.2f dB', snr_lp), ...
                   sprintf('LP   THD+N: %6.3f %%', 100 * thd_lp), ...
                   sprintf('LP   BER(PCM): %s', safe_fmt_ber(ber_pcm_lp))
               };

        if strcmpi(m, 'BPSK')
            txt{end + 1} = sprintf('BER(DIGITAL): %s', safe_fmt_ber(ber_dig)); %#ok<AGROW>
        end

        nf = getfield_safe(denoiseInfo, 'butter_n', NaN);
        passRipple = getfield_safe(denoiseInfo, 'passRipple_dB', NaN);
        stopAtt = getfield_safe(denoiseInfo, 'stopAtt_dB', NaN);
        txt{end + 1} = sprintf('Butterworth n=%g, ripple=%.2f dB, stop>=%.1f dB', nf, passRipple, stopAtt);
        text(0, 0.95, txt, 'FontName', 'Consolas', 'FontSize', 11, 'VerticalAlignment', 'top');
    end

end

function val = getfield_safe(S, name, default)

    if isstruct(S) && isfield(S, name)
        val = S.(name);
    else
        val = default;
    end

end

function y = filtfilt_safe(info, x)

    try
        b = info.b; a = info.a; y = filtfilt(b, a, x);
    catch
        y = x;
    end

end

function s = safe_fmt_ber(ber)

    if isnan(ber) || ~isfinite(ber)
        s = 'N/A';
    else
        s = sprintf('%.4f', ber);
    end

end

function export_metrics_csv(results, outDir, baseTag)
    modes = fieldnames(results);
    Mode = strings(numel(modes), 1);
    snr_raw_db = nan(numel(modes), 1);
    thdn_raw_pct = nan(numel(modes), 1);
    ber_pcm_raw = nan(numel(modes), 1);
    snr_lp_db = nan(numel(modes), 1);
    thdn_lp_pct = nan(numel(modes), 1);
    ber_lp = nan(numel(modes), 1);
    ber_digital = nan(numel(modes), 1);

    for i = 1:numel(modes)
        m = modes{i}; R = results.(m);
        Mode(i) = string(m);
        snr_raw_db(i) = getfield_safe(R, 'snrDb_raw', NaN);
        thdn_raw_pct(i) = 100 * getfield_safe(R, 'thdn_raw', NaN);
        ber_pcm_raw(i) = getfield_safe(R, 'ber_pcm_raw', NaN);
        snr_lp_db(i) = getfield_safe(R, 'snrDb', NaN);
        thdn_lp_pct(i) = 100 * getfield_safe(R, 'thdn', NaN);
        ber_lp(i) = getfield_safe(R, 'ber_pcm', NaN);

        if strcmpi(m, 'BPSK')
            ber_digital(i) = getfield_safe(R, 'ber', NaN);
        end

    end

    T = table(Mode, snr_raw_db, thdn_raw_pct, ber_pcm_raw, snr_lp_db, thdn_lp_pct, ber_lp, ber_digital);
    fname = fullfile(outDir, sprintf('metrics_%s.csv', baseTag));

    try
        writetable(T, fname);
    catch
        % 兼容旧版本：使用低级写
        fid = fopen(fname, 'w');
        fprintf(fid, 'Mode,snr_raw_db,thdn_raw_pct,ber_pcm_raw,snr_lp_db,thdn_lp_pct,ber_lp,ber_digital\n');

        for i = 1:height(T)
            fprintf(fid, '%s,%.6g,%.6g,%.6g,%.6g,%.6g,%.6g,%.6g\n', T.Mode(i), T.snr_raw_db(i), T.thdn_raw_pct(i), T.ber_pcm_raw(i), T.snr_lp_db(i), T.thdn_lp_pct(i), T.ber_lp(i), T.ber_digital(i));
        end

        fclose(fid);
    end

end

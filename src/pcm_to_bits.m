function bits = pcm_to_bits(x, qbits, scale)
    %PCM_TO_BITS 将连续波形按统一幅度标尺量化为 qbits 位并展开为比特流（left-msb）
    % bits: 逻辑型列向量

    x = x(:);
    if nargin < 2 || isempty(qbits), qbits = 6; end

    if nargin < 3 || ~isfinite(scale) || scale <= 0
        scale = max(1e-12, max(abs(x)));
    end

    % 幅度归一化并量化到 [0, 2^qbits-1]
    xn = max(min(x / scale, 1), -1);
    vals = uint32(round((double(2 ^ qbits - 1) / 2) * (xn + 1)));
    % 展平为比特（left-msb）
    bm = de2bi(double(vals), qbits, 'left-msb');
    bits = reshape(bm.', [], 1) > 0;
end

classdef plots

    methods (Static)

        function time_spec(x, fs, outPrefix, saveFig, ttl)
            x = x(:);
            Nfft = 4096;
            [~, F, T, P] = spectrogram(x, hann(512), 384, Nfft, fs, 'yaxis');
            vis = 'on'; if saveFig, vis = 'off'; end
            f = figure('Visible', vis, 'Position', [50 50 1100 400]);
            subplot(1, 2, 1); plot((0:numel(x) - 1) / fs, x); grid on; xlabel('Time/s'); ylabel('Amp'); title(ttl);
            subplot(1, 2, 2); surf(T, F, 10 * log10(P + eps), 'edgecolor', 'none'); axis tight; view(0, 90);
            ylim([0 10e3]); colormap turbo; colorbar; title('Spectrogram (dB)'); xlabel('Time/s'); ylabel('Hz');

            if saveFig
                exportgraphics(f, [outPrefix, '.png'], 'Resolution', 150);
                close(f);
            end

        end

    end

end

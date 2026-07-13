% FFT analysis for synthesized audio file.
clear; clc; close all;

% Prefer generated.wav from synth script, fallback to synth_music_20s.wav.
candidateFiles = {'generated.wav', 'synth_music_20s.wav'};
audioFile = '';
for i = 1:numel(candidateFiles)
    if exist(candidateFiles{i}, 'file')
        audioFile = candidateFiles{i};
        break;
    end
end

if isempty(audioFile)
    error('No audio file found. Run synth_music.m first to generate generated.wav.');
end

[x, fs] = audioread(audioFile);
if size(x, 2) > 1
    x = mean(x, 2); % convert stereo to mono for analysis
end

N = length(x);
X = fft(x);
P2 = abs(X / N);
P1 = P2(1:floor(N/2) + 1);
if numel(P1) > 2
    P1(2:end-1) = 2 * P1(2:end-1);
end
f = fs * (0:floor(N/2)) / N;

% dB spectrum (avoid log(0))
P1dB = 20 * log10(P1 + 1e-12);

% Report strongest frequency bins
[~, idx] = sort(P1, 'descend');
topK = min(8, numel(idx));
topFreq = f(idx(1:topK));
topAmp = P1(idx(1:topK));

fprintf('Analyzing file: %s\n', audioFile);
fprintf('Sample rate: %d Hz, length: %.2f s\n', fs, N/fs);
fprintf('Top %d spectral peaks:\n', topK);
for k = 1:topK
    fprintf('  %2d) %8.2f Hz, amp = %.6f\n', k, topFreq(k), topAmp(k));
end

t = (0:N-1) / fs;

figure('Name', 'Audio FFT Analysis', 'Color', 'w');

subplot(3,1,1);
plot(t, x, 'b');
grid on;
xlabel('Time (s)');
ylabel('Amplitude');
title(['Waveform - ', audioFile]);

subplot(3,1,2);
plot(f, P1, 'r');
grid on;
xlabel('Frequency (Hz)');
ylabel('|P1(f)|');
title('Single-Sided Amplitude Spectrum');
xlim([0, min(5000, fs/2)]);

subplot(3,1,3);
plot(f, P1dB, 'k');
grid on;
xlabel('Frequency (Hz)');
ylabel('Magnitude (dB)');
title('Single-Sided Spectrum (dB)');
xlim([0, min(5000, fs/2)]);

figure('Name', 'Spectrogram', 'Color', 'w');
window = 1024;
noverlap = round(0.75 * window);
nfft = 2048;
spectrogram(x, window, noverlap, nfft, fs, 'yaxis');
title(['Spectrogram - ', audioFile]);
colorbar;

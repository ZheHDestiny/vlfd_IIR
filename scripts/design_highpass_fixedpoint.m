% Robust high-pass redesign for fixed-width RTL (same order/width/hardware form).
% Strategy:
% 1) Keep 4th-order, Q1.16, 18-bit coefficients.
% 2) Search cutoff/section-order/gain-split combinations under current RTL-like
%    model: 24-bit internal states + rounding + saturation.
clear; clc; close all;

%% ================== User Parameters ==================
inFile = 'generated.wav';
outFile = 'generated_hp.wav';
outFileRTL = 'generated_hp_rtl.wav';

hpOrder = 4;
fcCandidates = [700 800 900 1000 1100 1200 1300];
gainSplitCandidates = [0.50 0.75 1.00 1.25 1.50];

coeffWidth = 18;
fracBits = 16;
audioOutBits = 16;

zeroEvalLen = 4096;
zeroTailStart = 1024;
%% =====================================================

if ~exist(inFile, 'file')
    error('Input file %s not found. Run synth_music.m first.', inFile);
end

[x, fs] = audioread(inFile);
if size(x, 2) > 1
    x = mean(x, 2);
end

maxVal = 2^(coeffWidth-1) - 1;
minVal = -2^(coeffWidth-1) + 1;

best.cost = inf;
best.valid = false;

for fc = fcCandidates
    if fc <= 0 || fc >= fs/2
        continue;
    end

    [b, a] = butter(hpOrder, fc/(fs/2), 'high');
    sos0 = tf2sos(b, a);
    numSOS = size(sos0, 1);
    if numSOS ~= 2
        fprintf('Skip fc=%g: expected 2 SOS, got %d\n', fc, numSOS);
        continue;
    end

    % For 2 sections, test both orders.
    perms2 = [1 2; 2 1];
    for p = 1:size(perms2, 1)
        sosOrd = sos0(perms2(p,:), :);

        for g = gainSplitCandidates
            sos = sosOrd;
            % Gain split: section1 numerator * g, section2 numerator / g
            sos(1,1:3) = sos(1,1:3) * g;
            sos(2,1:3) = sos(2,1:3) / g;

            [q, clipCnt] = quantize_sos_q(sos, fracBits, minVal, maxVal);

            y_rtl_int16 = run_rtl_like_filter_24_round(x, q, fracBits);
            y_rtl = double(y_rtl_int16) / 32768;

            satRatio = mean(y_rtl_int16 >= 32767 | y_rtl_int16 <= -32768);
            zeroResp = run_zero_response(q, fracBits, zeroEvalLen);
            zeroTail = double(zeroResp(zeroTailStart:end));
            zeroTailRms = sqrt(mean(zeroTail.^2));
            zeroTailMeanAbs = mean(abs(zeroTail));

            % Cost: prioritize zero-input stability, then saturation and clipping.
            cost = 8.0*zeroTailRms + 2.5*zeroTailMeanAbs + 2.0e5*satRatio + 400.0*clipCnt;

            if cost < best.cost
                best.valid = true;
                best.cost = cost;
                best.fc = fc;
                best.g = g;
                best.perm = perms2(p,:);
                best.sos = sos;
                best.q = q;
                best.clipCnt = clipCnt;
                best.satRatio = satRatio;
                best.zeroTailRms = zeroTailRms;
                best.zeroTailMeanAbs = zeroTailMeanAbs;
                best.y_rtl_int16 = y_rtl_int16;
                best.y_rtl = y_rtl;
            end
        end
    end
end

if ~best.valid
    error('No valid candidate found in search space.');
end

audiowrite(outFile, best.y_rtl, fs);
audiowrite(outFileRTL, best.y_rtl, fs);

% Save search summary for traceability.
fid = fopen('design_search_summary.txt', 'w');
if fid > 0
    fprintf(fid, 'Best candidate\n');
    fprintf(fid, 'fc=%.2f Hz\n', best.fc);
    fprintf(fid, 'section_order=[%d %d]\n', best.perm(1), best.perm(2));
    fprintf(fid, 'gain_split=%.4f\n', best.g);
    fprintf(fid, 'clip_count=%d\n', best.clipCnt);
    fprintf(fid, 'sat_ratio=%.6f\n', best.satRatio);
    fprintf(fid, 'zero_tail_rms=%.6f\n', best.zeroTailRms);
    fprintf(fid, 'zero_tail_mean_abs=%.6f\n', best.zeroTailMeanAbs);
    fclose(fid);
end

N = length(x);
X = fft(x);
Y = fft(best.y_rtl);
P1x = abs(X / N);
P1y = abs(Y / N);
P1x = P1x(1:floor(N/2)+1);
P1y = P1y(1:floor(N/2)+1);
if numel(P1x) > 2
    P1x(2:end-1) = 2 * P1x(2:end-1);
    P1y(2:end-1) = 2 * P1y(2:end-1);
end
f = fs * (0:floor(N/2)) / N;

figure('Name', 'Robust HPF Result', 'Color', 'w');
subplot(2,1,1);
plot(f, 20*log10(P1x + 1e-12), 'b'); hold on;
plot(f, 20*log10(P1y + 1e-12), 'r');
grid on;
xlim([0, min(5000, fs/2)]);
xlabel('Frequency (Hz)');
ylabel('Magnitude (dB)');
title('Spectrum Before/After HPF (Robust Search)');
legend('Original', 'Filtered (RTL model)');

subplot(2,1,2);
tt = (0:N-1) / fs;
plot(tt, x, 'Color', [0.2 0.2 0.8]); hold on;
plot(tt, best.y_rtl, 'Color', [0.8 0.2 0.2]);
grid on;
xlabel('Time (s)');
ylabel('Amplitude');
title('Waveform Before/After HPF (Robust Search)');
legend('Original', 'Filtered');

fprintf('\n================ Robust Filter Design Summary ================\n');
fprintf('Input file          : %s\n', inFile);
fprintf('Output file         : %s\n', outFile);
fprintf('RTL-sim output file : %s\n', outFileRTL);
fprintf('Sample rate         : %d Hz\n', fs);
fprintf('Filter type         : Butterworth High-pass\n');
fprintf('Order               : %d (SOS sections = 2)\n', hpOrder);
fprintf('Chosen cutoff       : %.2f Hz\n', best.fc);
fprintf('Chosen section order: [%d %d]\n', best.perm(1), best.perm(2));
fprintf('Chosen gain split   : %.4f\n', best.g);
fprintf('Coeff format        : %d-bit signed, Q1.%d\n', coeffWidth, fracBits);
fprintf('Audio output width  : %d-bit signed\n', audioOutBits);
fprintf('Coeff clip count    : %d\n', best.clipCnt);
fprintf('Saturation ratio    : %.6f\n', best.satRatio);
fprintf('Zero tail RMS       : %.6f\n', best.zeroTailRms);
fprintf('Zero tail mean|x|   : %.6f\n', best.zeroTailMeanAbs);

fprintf('\nFloating SOS [b0 b1 b2 a0 a1 a2]:\n');
disp(best.sos);

fprintf('Q1.%d integer coeffs per section [b0 b1 b2 a1 a2]:\n', fracBits);
disp(best.q);

fprintf('\n========== RTL-ready Verilog localparams ==========\n');
for s = 1:2
    fprintf('localparam signed [17:0] B0_sec%d = %s;\n', s, fmt18(best.q(s,1)));
    fprintf('localparam signed [17:0] B1_sec%d = %s;\n', s, fmt18(best.q(s,2)));
    fprintf('localparam signed [17:0] B2_sec%d = %s;\n', s, fmt18(best.q(s,3)));
    fprintf('localparam signed [17:0] A1_sec%d = %s;\n', s, fmt18(best.q(s,4)));
    fprintf('localparam signed [17:0] A2_sec%d = %s;\n\n', s, fmt18(best.q(s,5)));
end

fprintf('Done. Robust HP audio saved to %s\n', outFile);
fprintf('Done. Robust RTL-like output saved to %s\n', outFileRTL);

function s = fmt18(v)
if v >= 0
    s = sprintf('18''sd%d', v);
else
    s = sprintf('-18''sd%d', -v);
end
end

function [q, clipCnt] = quantize_sos_q(sos, fracBits, minVal, maxVal)
numSOS = size(sos, 1);
q = zeros(numSOS, 5);
clipCnt = 0;
scale = 2^fracBits;

for s = 1:numSOS
    b0 = sos(s,1); b1 = sos(s,2); b2 = sos(s,3);
    a0 = sos(s,4); a1 = sos(s,5); a2 = sos(s,6);

    if abs(a0 - 1) > 1e-12
        b0 = b0 / a0; b1 = b1 / a0; b2 = b2 / a0;
        a1 = a1 / a0; a2 = a2 / a0;
    end

    vals = [b0, b1, b2, a1, a2] * scale;
    valsQ = round(vals);
    valsQ_clipped = min(max(valsQ, minVal), maxVal);
    clipCnt = clipCnt + sum(valsQ ~= valsQ_clipped);
    q(s, :) = valsQ_clipped;
end
end

function y_int16 = run_rtl_like_filter_24_round(x, q, fracBits)
numSOS = size(q, 1);
N = length(x);

% Input quantization to signed 16-bit
x_int16 = round(x * 32768);
x_int16 = max(min(x_int16, 32767), -32768);
x_int16 = int32(x_int16);

% top.x_in expansion: sign-extend then << 6 to 24-bit path
x_int24 = bitshift(x_int16, 6);

% Per-section states
x1 = zeros(numSOS, 1, 'int64');
x2 = zeros(numSOS, 1, 'int64');
y1 = zeros(numSOS, 1, 'int64');
y2 = zeros(numSOS, 1, 'int64');

y_int16 = zeros(N, 1, 'int16');

for n = 1:N
    stage_in = int64(x_int24(n));

    for s = 1:numSOS
        b0 = int64(q(s,1));
        b1 = int64(q(s,2));
        b2 = int64(q(s,3));
        a1 = int64(q(s,4));
        a2 = int64(q(s,5));

        % biquad_df1 acc = b0*x + b1*x1 + b2*x2 - a1*y1 - a2*y2
        acc = b0 * int64(stage_in) + ...
              b1 * int64(x1(s)) + ...
              b2 * int64(x2(s)) - ...
              a1 * int64(y1(s)) - ...
              a2 * int64(y2(s));

        % Match RTL behavior: add 0.5 LSB then arithmetic shift.
        y_now = bitshift(acc + bitshift(int64(1), fracBits - 1), -fracBits);

        % Saturate per section to 24-bit signed range.
        if y_now > 8388607
            y_now = int64(8388607);
        elseif y_now < -8388608
            y_now = int64(-8388608);
        end

        % Update section state
        x2(s) = x1(s);
        x1(s) = stage_in;
        y2(s) = y1(s);
        y1(s) = y_now;

        stage_in = y_now;
    end

    % top output: +2^5 rounding then >>>6 back to 16-bit
    out16 = bitshift(stage_in + int64(32), -6);
    if out16 > 32767
        out16 = int64(32767);
    elseif out16 < -32768
        out16 = int64(-32768);
    end

    y_int16(n) = int16(out16);
end
end

function y_int16 = run_zero_response(q, fracBits, N)
z = zeros(N, 1);
y_int16 = run_rtl_like_filter_24_round(z, q, fracBits);
end

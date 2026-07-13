% Board-friendly music synthesis (~20s): reduce LF stress while keeping melody.
% This lowers fixed-point IIR limit-cycle risk without changing hardware.
clear; clc;

fs = 44100;
dur = 20;
t = (0:1/fs:dur-1/fs)';

% ===== Low-frequency layer (lighter bass, no sub-bass) =====
bassNotes = [82.41, 98.00, 110.00, 73.42];  % E2, G2, A2, D2
bass = zeros(size(t));
segmentLen = 2;

for k = 1:numel(bassNotes)
    idx = t >= (k-1)*segmentLen & t < k*segmentLen;
    tt = t(idx) - (k-1)*segmentLen;

    env = exp(-3.2 * tt);
    fundamental = sin(2*pi*bassNotes(k)*tt);
    second = 0.35 * sin(2*pi*(2*bassNotes(k))*tt);

    bass(idx) = (0.75*fundamental + 0.25*second) .* env;
end

patternDur = numel(bassNotes) * segmentLen;
if dur > patternDur
    bass = repmat(bass(1:patternDur*fs), ceil(dur/patternDur), 1);
    bass = bass(1:numel(t));
end

% ===== Lead melody =====
noteDur = 0.5;
leadNotes = [
    659.25, 783.99, 880.00, 987.77, ...
    1046.50, 987.77, 880.00, 783.99, ...
    698.46, 880.00, 987.77, 1174.66, ...
    1318.51, 1174.66, 987.77, 880.00
];

lead = zeros(size(t));
for n = 1:numel(leadNotes)
    t0 = (n-1) * noteDur;
    t1 = min(n * noteDur, dur);
    idx = t >= t0 & t < t1;
    if ~any(idx)
        continue;
    end

    tt = t(idx) - t0;
    f = leadNotes(n);

    atk = min(0.03, noteDur/4);
    rel = min(0.08, noteDur/3);
    env = ones(size(tt));
    env(tt < atk) = tt(tt < atk) / atk;
    env(tt > (t1-t0-rel)) = max(0, (t1-t0-tt(tt > (t1-t0-rel))) / rel);

    sig = 0.72*sin(2*pi*f*tt) + 0.2*sin(2*pi*2*f*tt) + 0.08*sin(2*pi*3*f*tt);
    lead(idx) = sig .* env;
end

leadPatternDur = numel(leadNotes) * noteDur;
if dur > leadPatternDur
    lead = repmat(lead(1:round(leadPatternDur*fs)), ceil(dur/leadPatternDur), 1);
    lead = lead(1:numel(t));
end

% ===== Percussive texture =====
beat = zeros(size(t));
beatPeriod = 0.5;
for b = 0:beatPeriod:dur-beatPeriod
    idx = t >= b & t < (b + 0.04);
    tt = t(idx) - b;
    beat(idx) = 0.10 * sin(2*pi*170*tt) .* exp(-55*tt);
end

% ===== Mix =====
y = 0.32*bass + 0.55*lead + 0.13*beat;

% DC blocker / gentle high-pass pre-emphasis to reduce ultra-low content.
% y_hp[n] = y[n] - y[n-1] + alpha*y_hp[n-1]
alpha = 0.995;
y_hp = zeros(size(y));
for n = 2:numel(y)
    y_hp(n) = y(n) - y(n-1) + alpha * y_hp(n-1);
end

% Soft limiter keeps peaks away from fixed-point hard clipping.
drive = 1.25;
y_soft = tanh(drive * y_hp) / tanh(drive);

y_out = y_soft ./ max(abs(y_soft) + 1e-9);

sound(y_out, fs);
audiowrite('generated.wav', y_out, fs);

disp('Done: generated board-friendly generated.wav and started playback.');
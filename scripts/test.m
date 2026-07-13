% 清理环境
clear; clc; close all;

%% 1. 读取原始音频
filename = 'generated.wav';
if ~isfile(filename)
    error('未找到 generated.wav，请确保文件在当前工作目录中。');
end
[x, fs] = audioread(filename);

% 如果是双声道（立体声），取平均转换为单声道处理
if size(x, 2) > 1
    x = mean(x, 2);
end

%% 2. 提取并转换滤波器系数
% RTL 中使用了右移 16 位的操作，说明系数是 Q16 定点数格式 
Q = 65536;

% --- 第一级 (sec1) 系数 [cite: 31] ---
% 依据 x_diff 逻辑推导的折叠乘数 
b0_1 = 65499 / Q;
b1_1 = -2 * 65499 / Q;
b2_1 = 65499 / Q;
a1_1 = -111616 / Q;
a2_1 = 47732 / Q;

B1 = [b0_1, b1_1, b2_1];
A1 = [1, a1_1, a2_1]; % MATLAB 的 A 数组首位始终为 1

% --- 第二级 (sec2) 系数 [cite: 32] ---
b0_2 = 52429 / Q;
b1_2 = -2 * 52429 / Q;
b2_2 = 52429 / Q;
a1_2 = -121265 / Q;
a2_2 = 57524 / Q;

B2 = [b0_2, b1_2, b2_2];
A2 = [1, a1_2, a2_2];

%% 3. 应用滤波器 (两级级联)
% 模拟 RTL 中的 u_sec1 和 u_sec2 级联连接 
y_sec1 = filter(B1, A1, x);
y_filtered = filter(B2, A2, y_sec1);

%% 4. 计算频谱并绘制对比图 (Figure 1)
N = length(x);
f = (0:floor(N/2)-1) * (fs / N);

X_fft = fft(x);
Y_fft = fft(y_filtered);
X_mag_dB = 20 * log10(abs(X_fft(1:floor(N/2))) + eps);
Y_mag_dB = 20 * log10(abs(Y_fft(1:floor(N/2))) + eps);

% 【新增优化】：对密集的 FFT 频谱进行滑动平均平滑，这样更容易看清整体包络线条
% 如果你更喜欢看原始的毛刺感，可以把这两行注释掉
window_span = 50; % 平滑窗口大小，可根据喜好微调
X_mag_dB_smooth = smoothdata(X_mag_dB, 'movmean', window_span);
Y_mag_dB_smooth = smoothdata(Y_mag_dB, 'movmean', window_span);

figure('Name', '频谱对比图', 'Color', 'w');

% 【修改 1】：使用带透明度的 RGB 颜色 [R G B Alpha]，Alpha=0.7 表示 70% 不透明度
% 【修改 2】：将 LineWidth 降低到 0.5 甚至 0.3
plot(f, X_mag_dB_smooth, 'Color', [0 0 1 0.7], 'LineWidth', 0.5); % 半透明蓝色
hold on;
plot(f, Y_mag_dB_smooth, 'Color', [1 0 0 0.7], 'LineWidth', 0.5); % 半透明红色

grid on;
title('滤波前后音频频谱对比');
xlabel('频率 (Hz)');
ylabel('幅度 (dB)');
legend('原始音频 (generated.wav)', '滤波后音频(fpga_filtered.wav)');

% 【修改 3】：既然你的滤波器截止频率在 1000Hz 左右，我们没必要看 20kHz 那么远。
% 将 X 轴限制在低频段（比如 0 ~ 4000 Hz），能更清晰地看到低频被滤除的那个“坡度”。
xlim([0, 4000]);
%% 5. 绘制滤波后音频的时频图 (Figure 2)
figure('Name', '滤波后时频图', 'Color', 'w');
% 使用 spectrogram 绘制时频图
% 参数：信号, 窗长度, 重叠长度, FFT点数, 采样率, 沿Y轴显示频率
window_size = 1024;
overlap = 512;
nfft = 1024;

spectrogram(y_filtered, window_size, overlap, nfft, fs, 'yaxis');
title('滤波后音频时频图 (Spectrogram)');
colormap('jet'); % 使用更直观的热力图颜色
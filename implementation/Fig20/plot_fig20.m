% Fig. 20: Tx-to-tag distance impact on throughput and BER (Dual Y-Axis).
% Render vector PDF figure20.pdf from results/fig20_plot_data.csv.

clear; close all; clc;

%% ========================================================================
%% Figure style configuration
%% ========================================================================
CONFIG.figWidthInches  = 6.5;
CONFIG.figHeightInches = 4.8;
CONFIG.labelFontSize   = 26;
CONFIG.tickFontSize    = 22;
CONFIG.legendFontSize  = 18;

CONFIG.leftAxis.name   = 'Throughput (kbps)';
CONFIG.leftAxis.limits = [0, 360];
CONFIG.leftAxis.ticks  = 0:100:300;

CONFIG.rightAxis.name  = 'BER';
CONFIG.rightAxis.limits= [1e-3, 3.5];
CONFIG.rightAxis.ticks = [1e-3, 1e-2, 1e-1, 1];
CONFIG.rightAxis.labels= {'10^{-3}', '10^{-2}', '10^{-1}', '10^{0}'};

CONFIG.barWidthRatio   = 0.17;
CONFIG.barOffset       = CONFIG.barWidthRatio / 2;
CONFIG.barFaceAlpha    = 0.35;
CONFIG.barLineWidth    = 2.0;

CONFIG.lineWidth       = 3.0;
CONFIG.markerSize      = 9;

CONFIG.colors          = [
    0.00 0.45 0.74;
    0.85 0.33 0.10;
];
CONFIG.legendNames     = {'R2D throughput', 'PD throughput', 'R2D BER', 'PD BER'};
CONFIG.legendLocation  = 'northwest';
%% ========================================================================

%% 1. Load data
scriptDir = fileparts(mfilename('fullpath'));
addpath(fullfile(fileparts(scriptDir), 'src'), fullfile(scriptDir, 'scripts'));
dataPath = fullfile(scriptDir, 'results', 'fig20_plot_data.csv');
if ~isfile(dataPath)
    error('Missing result file: %s. Run run_fig20 first.', dataPath);
end

data = readtable(dataPath, 'TextType', 'string');
distancesM    = data.distance_m(:);
r2dThroughput = data.r2d_throughput_kbps(:);
pdThroughput  = data.pd_throughput_kbps(:);
r2dBer        = data.r2d_ber(:);
pdBer         = data.pd_ber(:);
x             = 1:numel(distancesM);

%% 2. Configure figure and axes
figP = figure('Color', [1 1 1], 'Units', 'inches', ...
    'Position', [1 1 CONFIG.figWidthInches CONFIG.figHeightInches]);
if isprop(figP, 'Theme'), figP.Theme = 'light'; end
set(figP, 'PaperUnits', 'inches', 'PaperPosition', [0 0 CONFIG.figWidthInches CONFIG.figHeightInches], ...
    'PaperSize', [CONFIG.figWidthInches CONFIG.figHeightInches]);

ax = axes('Parent', figP, 'Color', [1 1 1], 'Units', 'normalized', ...
    'Position', [0.14 0.25 0.72 0.64]);
if isprop(ax, 'Toolbar'), ax.Toolbar.Visible = 'off'; end
hold(ax, 'on'); box(ax, 'on');

%% 3. Right Y-axis: log-scale BER bars
yyaxis(ax, 'right');
set(ax, 'YScale', 'log');
ylim(ax, CONFIG.rightAxis.limits);
yticks(ax, CONFIG.rightAxis.ticks);
yticklabels(ax, CONFIG.rightAxis.labels);
ax.YAxis(2).Color = 'k';
ylabel(ax, CONFIG.rightAxis.name, 'FontSize', CONFIG.labelFontSize, 'Color', 'k');

b1 = bar(ax, x - CONFIG.barOffset, r2dBer, CONFIG.barWidthRatio, ...
    'BaseValue', CONFIG.rightAxis.limits(1), 'FaceColor', CONFIG.colors(1, :), ...
    'FaceAlpha', CONFIG.barFaceAlpha, 'EdgeColor', CONFIG.colors(1, :), ...
    'LineWidth', CONFIG.barLineWidth);
b2 = bar(ax, x + CONFIG.barOffset, pdBer, CONFIG.barWidthRatio, ...
    'BaseValue', CONFIG.rightAxis.limits(1), 'FaceColor', CONFIG.colors(2, :), ...
    'FaceAlpha', CONFIG.barFaceAlpha, 'EdgeColor', CONFIG.colors(2, :), ...
    'LineWidth', CONFIG.barLineWidth);

%% 4. Left Y-axis: linear throughput curves
yyaxis(ax, 'left');
ylim(ax, CONFIG.leftAxis.limits);
yticks(ax, CONFIG.leftAxis.ticks);
ax.YAxis(1).Color = 'k';
ylabel(ax, CONFIG.leftAxis.name, 'FontSize', CONFIG.labelFontSize, 'Color', 'k');

l1 = plot(ax, x, r2dThroughput, '-o', 'Color', CONFIG.colors(1, :), ...
    'LineWidth', CONFIG.lineWidth, 'MarkerSize', CONFIG.markerSize, ...
    'MarkerFaceColor', CONFIG.colors(1, :));
l2 = plot(ax, x, pdThroughput, '-s', 'Color', CONFIG.colors(2, :), ...
    'LineWidth', CONFIG.lineWidth, 'MarkerSize', CONFIG.markerSize, ...
    'MarkerFaceColor', CONFIG.colors(2, :));

%% 5. Format axes, grid, and legend
xlim(ax, [0.5, numel(distancesM) + 0.5]);
xticks(ax, x);
xticklabels(ax, compose('%.1f', distancesM));
xlabel(ax, 'Tx-to-tag distance (m)', 'FontSize', CONFIG.labelFontSize, 'Color', 'k');
set(ax, 'FontSize', CONFIG.tickFontSize, 'LineWidth', 0.9, 'XGrid', 'on', ...
    'YGrid', 'on', 'XColor', 'k');
ax.GridLineStyle = '--'; ax.GridColor = [0.75 0.75 0.75]; ax.GridAlpha = 0.55;
ax.Layer = 'bottom';
pbaspect(ax, [1.2 1 1]);

lgd = legend(ax, [l1 l2 b1 b2], CONFIG.legendNames, ...
    'Location', CONFIG.legendLocation, 'NumColumns', 2, 'Box', 'on', ...
    'Color', [1 1 1], 'EdgeColor', [0.5 0.5 0.5], ...
    'FontSize', CONFIG.legendFontSize, 'TextColor', 'k');
lgd.ItemTokenSize = [20 10];
lgd.Units = 'normalized';
legendPosition = lgd.Position;
legendPosition(1) = legendPosition(1) - 0.015;
legendPosition(2) = legendPosition(2) + 0.022;
lgd.Position = legendPosition;

%% 6. Export vector PDF
pdfPath = fullfile(scriptDir, 'figure20.pdf');
exportgraphics(figP, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
crop_pdf(pdfPath);
close(figP);
fprintf('[Fig20] Saved vector PDF: %s\n', pdfPath);

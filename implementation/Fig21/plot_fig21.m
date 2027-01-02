% Fig. 21: BER versus the number of covered symbols per tag bit (r=1, 2, 4).
% Render vector PDF figure21.pdf from results/fig21_plot_data.csv.

clear; close all; clc;

%% ========================================================================
%% Figure style configuration
%% ========================================================================
CONFIG.figWidthInches  = 6.5;
CONFIG.figHeightInches = 4.8;
CONFIG.labelFontSize   = 26;
CONFIG.tickFontSize    = 22;
CONFIG.legendFontSize  = 18;

CONFIG.yLimits         = [1e-3, 1];
CONFIG.yTicks          = [1e-3, 1e-2, 1e-1, 1];
CONFIG.yTickLabels     = {'10^{-3}', '10^{-2}', '10^{-1}', '10^{0}'};

CONFIG.barWidthRatio   = 0.17;
CONFIG.barOffset       = CONFIG.barWidthRatio / 2;
CONFIG.barFaceAlpha    = 0.35;
CONFIG.barLineWidth    = 2.0;

CONFIG.colors          = [
    0.00 0.45 0.74;
    0.85 0.33 0.10;
];
CONFIG.legendNames     = {'R2D', 'PD'};
CONFIG.legendLocation  = 'northwest';
%% ========================================================================

%% 1. Load data
scriptDir = fileparts(mfilename('fullpath'));
addpath(fullfile(fileparts(scriptDir), 'src'), fullfile(scriptDir, 'scripts'));
dataPath = fullfile(scriptDir, 'results', 'fig21_plot_data.csv');
if ~isfile(dataPath)
    error('Missing result file: %s. Run run_fig21 first.', dataPath);
end

data = readtable(dataPath, 'TextType', 'string');
symbolCounts = data.covered_symbols(:);
r2dBer       = data.r2d_ber(:);
pdBer        = data.pd_ber(:);
x            = 1:numel(symbolCounts);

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

%% 3. Plot data series
set(ax, 'YScale', 'log');
ylim(ax, CONFIG.yLimits);
yticks(ax, CONFIG.yTicks);
yticklabels(ax, CONFIG.yTickLabels);

b1 = bar(ax, x - CONFIG.barOffset, r2dBer, CONFIG.barWidthRatio, ...
    'BaseValue', CONFIG.yLimits(1), 'FaceColor', CONFIG.colors(1, :), ...
    'FaceAlpha', CONFIG.barFaceAlpha, 'EdgeColor', CONFIG.colors(1, :), ...
    'LineWidth', CONFIG.barLineWidth);
b2 = bar(ax, x + CONFIG.barOffset, pdBer, CONFIG.barWidthRatio, ...
    'BaseValue', CONFIG.yLimits(1), 'FaceColor', CONFIG.colors(2, :), ...
    'FaceAlpha', CONFIG.barFaceAlpha, 'EdgeColor', CONFIG.colors(2, :), ...
    'LineWidth', CONFIG.barLineWidth);

%% 4. Format axes, grid, and legend
xlim(ax, [0.7, numel(symbolCounts) + 0.3]);
xticks(ax, x);
xticklabels(ax, string(symbolCounts));
xlabel(ax, 'OFDM symbols per tag bit', 'FontSize', CONFIG.labelFontSize, 'Color', 'k');
ylabel(ax, 'BER', 'FontSize', CONFIG.labelFontSize, 'Color', 'k');
ax.YAxis.Color = 'k';

set(ax, 'FontSize', CONFIG.tickFontSize, 'LineWidth', 0.9, 'XGrid', 'on', ...
    'YGrid', 'on', 'XColor', 'k');
ax.GridLineStyle = '--'; ax.GridColor = [0.75 0.75 0.75]; ax.GridAlpha = 0.55;
ax.Layer = 'bottom';
pbaspect(ax, [1.2 1 1]);

lgd = legend(ax, [b1 b2], CONFIG.legendNames, ...
    'Location', CONFIG.legendLocation, 'NumColumns', 2, 'Box', 'on', ...
    'Color', [1 1 1], 'EdgeColor', [0.5 0.5 0.5], ...
    'FontSize', CONFIG.legendFontSize, 'TextColor', 'k');
lgd.ItemTokenSize = [20 10];

%% 5. Export vector PDF
pdfPath = fullfile(scriptDir, 'figure21.pdf');
exportgraphics(figP, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
crop_pdf(pdfPath);
close(figP);
fprintf('[Fig21] Saved vector PDF: %s\n', pdfPath);

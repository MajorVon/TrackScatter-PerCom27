% Fig. 14: BER versus SNR for Pairwise Decode and Offline Decode.
% Render vector PDF figure14.pdf from results/figure14_data.csv.

clear; close all; clc;

%% ========================================================================
%% Figure style configuration
%% ========================================================================
CONFIG.figureSize      = [900, 600];
CONFIG.labelFontSize   = 32;
CONFIG.tickFontSize    = 30;
CONFIG.legendFontSize  = 30;

CONFIG.xLimits         = [2, 22];
CONFIG.xTicks          = 4:4:20;
CONFIG.yLimits         = [1e-4, 1];
CONFIG.yTicks          = 10.^(-4:0);
CONFIG.axisFloor       = 1e-4;

CONFIG.legendNames     = {'Pairwise Decode', 'Offline Decode'};
CONFIG.legendLocation  = 'northeast';
CONFIG.lineWidth       = 3.0;
CONFIG.markerSize      = 12;
CONFIG.lineStyles      = {'-s', '-+'};
CONFIG.colors          = [
    0.00 0.45 0.74;
    0.85 0.33 0.10;
];
%% ========================================================================

%% 1. Load data
scriptDir = fileparts(mfilename('fullpath'));
addpath(fullfile(fileparts(scriptDir), 'src'));
dataPath = fullfile(scriptDir, 'results', 'figure14_data.csv');
if ~isfile(dataPath)
    error('Missing result file: %s. Run run_fig14 first.', dataPath);
end

data = readtable(dataPath);
snr = data.SNR_dB(:);
values = [data.onlinePDBER(:), data.offlineDPBER(:)];

plotValues = values;
plotValues(plotValues == 0) = CONFIG.axisFloor / 10;

%% 2. Configure figure and axes
fig = figure('Color', [1 1 1], 'Position', [150 160 CONFIG.figureSize]);
if isprop(fig, 'Theme'), fig.Theme = 'light'; end
ax = axes('Parent', fig, 'Color', [1 1 1]);
if isprop(ax, 'Toolbar'), ax.Toolbar.Visible = 'off'; end
hold(ax, 'on'); box(ax, 'on');

%% 3. Plot data series
legendHandles = gobjects(2, 1);
for m = 1:2
    markerIndices = find(values(:, m) > 0);
    legendHandles(m) = plot(ax, snr, plotValues(:, m), CONFIG.lineStyles{m}, ...
        'Color', CONFIG.colors(m, :), 'LineWidth', CONFIG.lineWidth, ...
        'MarkerSize', CONFIG.markerSize, 'MarkerFaceColor', [1 1 1], ...
        'MarkerEdgeColor', CONFIG.colors(m, :), ...
        'MarkerIndices', markerIndices);
end

%% 4. Format axes, grid, and legend
xlabel(ax, 'SNR (dB)', 'FontSize', CONFIG.labelFontSize, 'Color', 'k');
ylabel(ax, 'BER', 'FontSize', CONFIG.labelFontSize, 'Color', 'k');
legend(ax, legendHandles, CONFIG.legendNames, ...
    'Location', CONFIG.legendLocation, 'Box', 'off', 'Color', 'none', ...
    'EdgeColor', 'none', 'FontSize', CONFIG.legendFontSize, 'TextColor', 'k');

xlim(ax, CONFIG.xLimits);
xticks(ax, CONFIG.xTicks);
set(ax, 'YScale', 'log');
ylim(ax, CONFIG.yLimits);
yticks(ax, CONFIG.yTicks);
ax.YTickLabel = arrayfun(@(e) sprintf('10^{%d}', e), log10(CONFIG.yTicks), 'UniformOutput', false);
ax.TickLabelInterpreter = 'tex';

set(ax, 'FontSize', CONFIG.tickFontSize, 'LineWidth', 1.2, ...
    'XGrid', 'on', 'YGrid', 'on', 'XColor', 'k', 'YColor', 'k', ...
    'TickLabelInterpreter', 'tex');
ax.XMinorGrid = 'off';
ax.YMinorGrid = 'on';
ax.GridLineStyle = '--';
ax.GridColor = [0.75 0.75 0.75];
ax.GridAlpha = 0.7;
ax.MinorGridLineStyle = ':';
ax.MinorGridColor = [0.70 0.70 0.70];
ax.MinorGridAlpha = 0.6;
ax.Layer = 'bottom';
ax.Position = [0.12 0.23 0.84 0.68];
pbaspect(ax, [1.35 1 1]);

%% 5. Export vector PDF
pdfPath = fullfile(scriptDir, 'figure14.pdf');
exportgraphics(fig, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
crop_pdf(pdfPath);
fprintf('[Fig14] Saved vector PDF: %s\n', pdfPath);
close(fig);

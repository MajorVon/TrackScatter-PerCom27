% Fig. 13(a): Paired soft-Hamming BCC path metric comparison (True bit = 0).
% Render vector PDF figure13a.pdf from results/figure13_bcc_noise_vs_illegal_results.mat.

clear; close all; clc;

%% ========================================================================
%% Figure style configuration
%% ========================================================================
CONFIG.figureSize      = [900, 600];
CONFIG.labelFontSize   = 32;
CONFIG.tickFontSize    = 30;
CONFIG.legendFontSize  = 30;

CONFIG.xLimits         = [3, 21];
CONFIG.xTicks          = 4:4:20;
CONFIG.yLimits         = [-0.35, 8.3];
CONFIG.yTicks          = 0:2:8;

CONFIG.lineWidth       = 3.0;
CONFIG.markerSize      = 12;
CONFIG.capSize         = 9;
CONFIG.xOffset         = 0.12;
CONFIG.prctileRange    = [2.5, 97.5];

CONFIG.colors          = [
    0.00 0.45 0.74;
    0.85 0.33 0.10;
];
CONFIG.legendNames     = {'No flip', 'Flip'};
CONFIG.legendLocation  = 'east';
%% ========================================================================

%% 1. Load data
scriptDir = fileparts(mfilename('fullpath'));
addpath(fullfile(fileparts(scriptDir), 'src'));
matPath = fullfile(scriptDir, 'results', 'figure13_bcc_noise_vs_illegal_results.mat');
if ~isfile(matPath)
    error('Missing result file: %s. Run run_fig13 first.', matPath);
end

load(matPath, 'results');
SNRs = results.snrList(:);
hyp0Metric = results.true0Hyp0Metric;
hyp1Metric = results.true0Hyp1Metric;

%% 2. Compute mean and 95% interval bounds
hyp0Mean = mean(hyp0Metric, 1, 'omitnan').';
hyp1Mean = mean(hyp1Metric, 1, 'omitnan').';
hyp0Low  = arrayfun(@(i) localPrctile(hyp0Metric(:, i), CONFIG.prctileRange(1)), 1:numel(SNRs)).';
hyp0High = arrayfun(@(i) localPrctile(hyp0Metric(:, i), CONFIG.prctileRange(2)), 1:numel(SNRs)).';
hyp1Low  = arrayfun(@(i) localPrctile(hyp1Metric(:, i), CONFIG.prctileRange(1)), 1:numel(SNRs)).';
hyp1High = arrayfun(@(i) localPrctile(hyp1Metric(:, i), CONFIG.prctileRange(2)), 1:numel(SNRs)).';

%% 3. Configure figure and axes
fig = figure('Color', [1 1 1], 'Position', [150 160 CONFIG.figureSize]);
if isprop(fig, 'Theme'), fig.Theme = 'light'; end
ax = axes('Parent', fig, 'Color', [1 1 1]);
if isprop(ax, 'Toolbar'), ax.Toolbar.Visible = 'off'; end
hold(ax, 'on'); box(ax, 'on');

%% 4. Plot error-bar curves
errorbar(ax, SNRs - CONFIG.xOffset, hyp0Mean, ...
    hyp0Mean - hyp0Low, hyp0High - hyp0Mean, '-s', ...
    'Color', CONFIG.colors(1, :), 'MarkerEdgeColor', CONFIG.colors(1, :), ...
    'LineWidth', CONFIG.lineWidth, 'MarkerSize', CONFIG.markerSize, ...
    'CapSize', CONFIG.capSize);
errorbar(ax, SNRs + CONFIG.xOffset, hyp1Mean, ...
    hyp1Mean - hyp1Low, hyp1High - hyp1Mean, '-+', ...
    'Color', CONFIG.colors(2, :), 'MarkerEdgeColor', CONFIG.colors(2, :), ...
    'LineWidth', CONFIG.lineWidth, 'MarkerSize', CONFIG.markerSize, ...
    'CapSize', CONFIG.capSize);

%% 5. Format axes, grid, and legend
xlabel(ax, 'SNR (dB)', 'FontSize', CONFIG.labelFontSize, 'Color', 'k');
ylabel(ax, 'Path metric', 'FontSize', CONFIG.labelFontSize, 'Color', 'k');

xlim(ax, CONFIG.xLimits);
xticks(ax, CONFIG.xTicks);
ylim(ax, CONFIG.yLimits);
yticks(ax, CONFIG.yTicks);

set(ax, 'FontSize', CONFIG.tickFontSize, 'LineWidth', 1.2, ...
    'XGrid', 'on', 'YGrid', 'on', 'XColor', 'k', 'YColor', 'k', ...
    'TickDir', 'in', 'TickLength', [0.012 0.012]);
ax.GridLineStyle = '--'; ax.GridColor = [0.78 0.78 0.78]; ax.GridAlpha = 0.75;
ax.Layer = 'bottom'; ax.Position = [0.12 0.23 0.84 0.68];
pbaspect(ax, [1.35 1 1]);

hHyp0Legend = plot(ax, NaN, NaN, '-s', 'Color', CONFIG.colors(1, :), ...
    'MarkerEdgeColor', CONFIG.colors(1, :), 'LineWidth', CONFIG.lineWidth, ...
    'MarkerSize', CONFIG.markerSize);
hHyp1Legend = plot(ax, NaN, NaN, '-+', 'Color', CONFIG.colors(2, :), ...
    'MarkerEdgeColor', CONFIG.colors(2, :), 'LineWidth', CONFIG.lineWidth, ...
    'MarkerSize', CONFIG.markerSize);

legend(ax, [hHyp0Legend hHyp1Legend], CONFIG.legendNames, ...
    'Location', CONFIG.legendLocation, 'Box', 'on', 'Color', [1 1 1], ...
    'EdgeColor', [0.5 0.5 0.5], 'FontSize', CONFIG.legendFontSize, 'TextColor', 'k');

%% 6. Export vector PDF
pdfPath = fullfile(scriptDir, 'figure13a.pdf');
exportgraphics(fig, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
crop_pdf(pdfPath);
close(fig);
fprintf('[Fig13a] Saved vector PDF: %s\n', pdfPath);

function q = localPrctile(values, percentile)
    values = values(:);
    values = values(~isnan(values));
    if isempty(values), q = NaN; else, q = prctile(values, percentile); end
end

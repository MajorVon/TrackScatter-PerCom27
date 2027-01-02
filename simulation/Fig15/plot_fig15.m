% Fig. 15: First-bit and full-sequence output times versus number of tag bits.
% Render vector PDF figure15.pdf from results/fig15_timing_sweep_summary.csv.

clear; close all; clc;

%% ========================================================================
%% Figure style configuration
%% ========================================================================
CONFIG.figWidthInches  = 8.5;
CONFIG.figHeightInches = 6.25;
CONFIG.fontName        = 'Helvetica';
CONFIG.labelFontSize   = 32;
CONFIG.tickFontSize    = 30;
CONFIG.legendFontSize  = 28;

CONFIG.barWidthRatio   = 0.85 / 4;
CONFIG.barOffsets      = [-0.48 / 4, 0.48 / 4];
CONFIG.faceAlpha       = 0.75;
CONFIG.lineWidth       = 1.5;

CONFIG.methodColors    = [
    0.00 0.45 0.74;
    0.85 0.33 0.10;
];

CONFIG.remainingColors = 0.45 * CONFIG.methodColors + 0.55 * ones(size(CONFIG.methodColors));

CONFIG.legendNames     = {'PD (first bit)', 'PD (remaining bits)', 'Offline Decode'};
CONFIG.legendLocation  = 'northwest';
%% ========================================================================

%% 1. Load data
scriptDir = fileparts(mfilename('fullpath'));
addpath(fullfile(fileparts(scriptDir), 'src'));
dataPath = fullfile(scriptDir, 'results', 'fig15_timing_sweep_summary.csv');
if ~isfile(dataPath)
    error('Missing result file: %s. Run run_fig15 first.', dataPath);
end

data = readtable(dataPath);
tagLengths     = double(data.tagLength(:));
onlineFirstMs  = double(data.onlineFirstOutputMeanMs(:));
onlineTotalMs  = double(data.onlineTotalMeanMs(:));
offlineFirstMs = double(data.offlineFirstOutputMeanMs(:));
offlineTotalMs = double(data.offlineTotalMeanMs(:));

%% 2. Configure figure and axes
fig = figure('Color', [1 1 1], 'Units', 'inches', ...
    'Position', [1 1 CONFIG.figWidthInches CONFIG.figHeightInches]);
if isprop(fig, 'Theme'), fig.Theme = 'light'; end
set(fig, 'PaperUnits', 'inches', 'PaperPositionMode', 'manual', ...
    'PaperPosition', [0 0 CONFIG.figWidthInches CONFIG.figHeightInches], ...
    'PaperSize', [CONFIG.figWidthInches CONFIG.figHeightInches]);

axesPosition = [0.12 0.23 0.84 0.68];
ax = axes('Parent', fig, 'Color', [1 1 1], 'Units', 'normalized', ...
    'Position', axesPosition);
if isprop(ax, 'Toolbar'), ax.Toolbar.Visible = 'off'; end
hold(ax, 'on'); box(ax, 'on');

%% 3. Plot data series
xPos = 1:numel(tagLengths);
maxTime = max([onlineTotalMs; offlineTotalMs]);
xlim(ax, [0.45, numel(tagLengths) + 0.55]);
ylim(ax, [0, maxTime * 1.18]);

for k = 1:numel(tagLengths)
    firstTimes = [onlineFirstMs(k), offlineFirstMs(k)];
    totalTimes = [onlineTotalMs(k), offlineTotalMs(k)];
    for m = 1:2
        center = xPos(k) + CONFIG.barOffsets(m);
        xLeft  = center - CONFIG.barWidthRatio / 2;
        xRight = center + CONFIG.barWidthRatio / 2;
        firstTime = firstTimes(m);
        totalTime = totalTimes(m);
        remainingTime = max(totalTime - firstTime, 0);

        patch(ax, [xLeft xRight xRight xLeft], ...
            [0 0 firstTime firstTime], CONFIG.methodColors(m, :), ...
            'FaceAlpha', CONFIG.faceAlpha, 'EdgeColor', CONFIG.methodColors(m, :), ...
            'LineWidth', CONFIG.lineWidth, 'HandleVisibility', 'off');

        if remainingTime > 0
            patch(ax, [xLeft xRight xRight xLeft], ...
                [firstTime firstTime totalTime totalTime], ...
                CONFIG.remainingColors(m, :), 'FaceAlpha', CONFIG.faceAlpha, ...
                'EdgeColor', CONFIG.remainingColors(m, :), 'LineWidth', CONFIG.lineWidth, ...
                'HandleVisibility', 'off');
        end
    end
end

%% 4. Format axes, grid, and legend
xticks(ax, xPos);
xticklabels(ax, string(tagLengths));
xlabel(ax, 'Number of tag bits', 'FontName', CONFIG.fontName, ...
    'FontSize', CONFIG.labelFontSize, 'Color', 'k');
ylabel(ax, 'Decoding time (ms)', 'FontName', CONFIG.fontName, ...
    'FontSize', CONFIG.labelFontSize, 'Color', 'k');

set(ax, 'FontName', CONFIG.fontName, 'FontSize', CONFIG.tickFontSize, ...
    'LineWidth', 1.2, 'XGrid', 'off', 'YGrid', 'on', ...
    'XColor', 'k', 'YColor', 'k', 'TickDir', 'in', ...
    'TickLength', [0.012 0.012], 'TickLabelInterpreter', 'tex');
ax.GridLineStyle = '--';
ax.GridColor = [0.75 0.75 0.75];
ax.GridAlpha = 0.55;
ax.Layer = 'bottom';
pbaspect(ax, [1.35 1 1]);

legendHandles = gobjects(3, 1);
legendHandles(1) = patch(ax, nan, nan, CONFIG.methodColors(1, :), ...
    'FaceAlpha', CONFIG.faceAlpha, 'EdgeColor', CONFIG.methodColors(1, :), ...
    'LineWidth', CONFIG.lineWidth);
legendHandles(2) = patch(ax, nan, nan, CONFIG.remainingColors(1, :), ...
    'FaceAlpha', CONFIG.faceAlpha, 'EdgeColor', CONFIG.remainingColors(1, :), ...
    'LineWidth', CONFIG.lineWidth);
legendHandles(3) = patch(ax, nan, nan, CONFIG.methodColors(2, :), ...
    'FaceAlpha', CONFIG.faceAlpha, 'EdgeColor', CONFIG.methodColors(2, :), ...
    'LineWidth', CONFIG.lineWidth);
legend(ax, legendHandles, CONFIG.legendNames, ...
    'Location', CONFIG.legendLocation, 'Box', 'on', 'Color', [1 1 1], ...
    'EdgeColor', [0.5 0.5 0.5], 'FontName', CONFIG.fontName, ...
    'FontSize', CONFIG.legendFontSize, 'TextColor', 'k', 'NumColumns', 1);

%% 5. Export vector PDF
pdfPath = fullfile(scriptDir, 'figure15.pdf');
exportgraphics(fig, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
crop_pdf(pdfPath);
fprintf('[Fig15] Saved vector PDF: %s\n', pdfPath);
close(fig);

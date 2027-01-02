% Fig. 18: BER comparison of single-symbol modulation across 5 baseline systems.
% Render vector PDF figure18.pdf from results/fig18_plot_data.csv.

clear; close all; clc;

%% ========================================================================
%% Figure style configuration
%% ========================================================================
CONFIG.figureSize      = [900, 600];
CONFIG.labelFontSize   = 30;
CONFIG.tickFontSize    = 26;
CONFIG.annotationFontSize = 24;
CONFIG.legendFontSize  = 20;

CONFIG.yLimits         = [1e-3, 1];
CONFIG.yTicks          = [1e-3, 1e-2, 1e-1, 1];
CONFIG.yTickLabels     = {'10^{-3}', '10^{-2}', '10^{-1}', '10^{0}'};

CONFIG.barWidth        = 0.12;
CONFIG.barFaceAlpha    = 0.75;
CONFIG.barLineWidth    = 1.5;

CONFIG.colors          = [
    0.00 0.35 0.70;
    0.40 0.65 0.68;
    0.90 0.62 0.00;
    0.82 0.25 0.06;
    0.45 0.12 0.56;
];
CONFIG.legendLocation  = 'northwest';
CONFIG.legendOffsetY   = 0.0;
%% ========================================================================

%% 1. Load data
scriptDir = fileparts(mfilename('fullpath'));
addpath(fullfile(fileparts(scriptDir), 'src'), fullfile(scriptDir, 'scripts'));
dataPath = fullfile(scriptDir, 'results', 'fig18_plot_data.csv');
if ~isfile(dataPath)
    error('Missing result file: %s. Run run_fig18 first.', dataPath);
end

data = readtable(dataPath, 'TextType', 'string');
x = 1:height(data);
barCenters = linspace(0.125, 0.875, numel(x));

%% 2. Configure figure and axes
fig = figure('Color', [1 1 1], 'Position', [150 160 CONFIG.figureSize]);
if isprop(fig, 'Theme'), fig.Theme = 'light'; end
ax = axes('Parent', fig, 'Color', [1 1 1]);
if isprop(ax, 'Toolbar'), ax.Toolbar.Visible = 'off'; end
hold(ax, 'on'); box(ax, 'on');
ax.Position = [0.12 0.16 0.84 0.67];
pbaspect(ax, [1.35 1 1]);

%% 3. Plot data series
bars = gobjects(numel(x), 1);
for k = 1:numel(x)
    left  = barCenters(k) - CONFIG.barWidth / 2;
    right = barCenters(k) + CONFIG.barWidth / 2;
    bars(k) = patch(ax, [left right right left], ...
        [CONFIG.yLimits(1) CONFIG.yLimits(1) data.ber(k) data.ber(k)], ...
        CONFIG.colors(k, :), 'FaceAlpha', CONFIG.barFaceAlpha, ...
        'EdgeColor', CONFIG.colors(k, :), 'LineWidth', CONFIG.barLineWidth);
    
    if isfinite(data.ber(k))
        valueLabel = sprintf('%.3f', data.ber(k));
        text(ax, barCenters(k), data.ber(k) * 1.05, valueLabel, ...
            'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
            'FontSize', CONFIG.annotationFontSize, 'Color', 'k', 'Interpreter', 'tex');
    end
end

%% 4. Format axes, grid, and legend
set(ax, 'YScale', 'log');
xlim(ax, [0 1]);
ylim(ax, CONFIG.yLimits);
xticks(ax, barCenters);
xticklabels(ax, repmat({''}, 1, numel(x)));
yticks(ax, CONFIG.yTicks);
yticklabels(ax, CONFIG.yTickLabels);

ylabel(ax, 'BER', 'FontSize', CONFIG.labelFontSize, 'Color', 'k');
xlabel(ax, 'Methods', 'FontSize', CONFIG.labelFontSize, 'Color', 'k');
set(ax, 'FontSize', CONFIG.tickFontSize, 'LineWidth', 1.2, ...
    'XGrid', 'off', 'YGrid', 'on', 'XColor', 'k', 'YColor', 'k', ...
    'TickLabelInterpreter', 'tex');
ax.GridLineStyle = '--'; ax.GridColor = [0.75 0.75 0.75];
ax.GridAlpha = 0.55; ax.Layer = 'bottom';

lgd = legend(ax, bars, cellstr(data.method), 'Location', CONFIG.legendLocation, ...
    'Orientation', 'vertical', 'NumColumns', 1, ...
    'FontName', ax.FontName, 'FontSize', CONFIG.legendFontSize, ...
    'TextColor', 'k', 'Interpreter', 'none');
lgd.Box = 'on'; lgd.Color = [1 1 1]; lgd.EdgeColor = [0.6 0.6 0.6];
lgd.ItemTokenSize = [18 10];
lgd.Units = 'normalized';
drawnow;
lgd.Position(2) = lgd.Position(2) + CONFIG.legendOffsetY * ax.Position(4);

%% 5. Export vector PDF
pdfPath = fullfile(scriptDir, 'figure18.pdf');
exportgraphics(fig, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
crop_pdf(pdfPath);
close(fig);
fprintf('[Fig18] Saved vector PDF: %s\n', pdfPath);

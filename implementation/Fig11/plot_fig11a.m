% Fig. 11(a): Direct-payload Hamming PMF and BER threshold sweep (Dual Y-Axis).
% Render vector PDF figure11a.pdf from results/fig11a_*.csv.

clear; close all; clc;

%% ========================================================================
%% Figure style configuration
%% ========================================================================
CONFIG.figWidthInches  = 6.5;
CONFIG.figHeightInches = 4.8;
CONFIG.fontName        = 'Helvetica';
CONFIG.labelFontSize   = 26;
CONFIG.xLabelFontSize  = 22;
CONFIG.tickFontSize    = 22;
CONFIG.legendFontSize  = 20;

CONFIG.leftAxis.name   = 'Probability';
CONFIG.leftAxis.limits = [0, 1.0];
CONFIG.leftAxis.ticks  = 0:0.2:1.0;

CONFIG.rightAxis.name  = 'BER';
CONFIG.rightAxis.limits= [1e-2, 1.0];
CONFIG.rightAxis.ticks = [1e-2, 1e-1, 1.0];
CONFIG.rightAxis.labels= {'10^{-2}', '10^{-1}', '10^{0}'};

CONFIG.maxDistance     = 26;
CONFIG.xMargin         = 1.5;
CONFIG.xTicks          = 0:13:26;

CONFIG.pmfColors       = [
    0.00 0.45 0.74;
    0.85 0.33 0.10;
];
CONFIG.berColor        = [0.49 0.18 0.56];
CONFIG.stepLineWidth   = 3.0;
CONFIG.berLineWidth    = 3.0;
CONFIG.berMarkerSize   = 10;
CONFIG.faceAlpha       = 0.35;

CONFIG.legendNames     = {'Tag bit = 0', 'Tag bit = 1', 'BER'};
CONFIG.legendLocation  = 'east';
%% ========================================================================

%% 1. Load data
scriptDir = fileparts(mfilename('fullpath'));
resultsDir = fullfile(scriptDir, 'results');
addpath(fullfile(fileparts(scriptDir), 'src'));

distributionPath = fullfile(resultsDir, 'fig11a_distribution_data.csv');
berPath          = fullfile(resultsDir, 'fig11a_ber_data.csv');
if ~isfile(distributionPath) || ~isfile(berPath)
    error('Missing result CSVs. Run run_fig11 first.');
end

distributionData = readtable(distributionPath);
berData          = readtable(berPath);

pmf0        = distributionData.tagbit0_probability;
pmf1        = distributionData.tagbit1_probability;
thresholds  = berData.hamming_threshold;
berOverall  = berData.overall_ber;

berThresholds = [2:4:22, 24].';
berRows       = ismember(thresholds, berThresholds);

%% 2. Configure figure and axes
figP = figure('Color', [1 1 1], 'Units', 'inches', ...
    'Position', [1 1 CONFIG.figWidthInches CONFIG.figHeightInches]);
if isprop(figP, 'Theme'), figP.Theme = 'light'; end
set(figP, 'PaperUnits', 'inches', 'PaperPositionMode', 'manual', ...
    'PaperPosition', [0 0 CONFIG.figWidthInches CONFIG.figHeightInches], ...
    'PaperSize', [CONFIG.figWidthInches CONFIG.figHeightInches]);

axesPosition = [0.14 0.16 0.72 0.72];
ax = axes('Parent', figP, 'Color', [1 1 1], 'Units', 'normalized', ...
    'Position', axesPosition);
if isprop(ax, 'Toolbar'), ax.Toolbar.Visible = 'off'; end
hold(ax, 'on'); box(ax, 'on');

%% 3. Left Y-axis: shaded step-area PMF
yyaxis(ax, 'left');
hammingEdges = -0.5:1:(CONFIG.maxDistance + 0.5);
localDrawStepArea(ax, hammingEdges, pmf0, CONFIG.pmfColors(1, :), CONFIG.stepLineWidth, CONFIG.faceAlpha);
localDrawStepArea(ax, hammingEdges, pmf1, CONFIG.pmfColors(2, :), CONFIG.stepLineWidth, CONFIG.faceAlpha);
ylim(ax, CONFIG.leftAxis.limits);
yticks(ax, CONFIG.leftAxis.ticks);
ax.YAxis(1).Color = 'k';
ylabel(ax, CONFIG.leftAxis.name, 'FontName', CONFIG.fontName, ...
    'FontSize', CONFIG.labelFontSize, 'Color', 'k');

legend0 = patch(ax, NaN, NaN, CONFIG.pmfColors(1, :), ...
    'FaceAlpha', CONFIG.faceAlpha, 'EdgeColor', CONFIG.pmfColors(1, :), ...
    'LineWidth', CONFIG.stepLineWidth, 'HandleVisibility', 'off');
legend1 = patch(ax, NaN, NaN, CONFIG.pmfColors(2, :), ...
    'FaceAlpha', CONFIG.faceAlpha, 'EdgeColor', CONFIG.pmfColors(2, :), ...
    'LineWidth', CONFIG.stepLineWidth, 'HandleVisibility', 'off');

%% 4. Right Y-axis: log-scale BER curve
yyaxis(ax, 'right');
lineHandle = plot(ax, berThresholds, berOverall(berRows), '-*', ...
    'Color', CONFIG.berColor, 'LineWidth', CONFIG.berLineWidth, ...
    'MarkerSize', CONFIG.berMarkerSize);
set(ax, 'YScale', 'log');
ylim(ax, CONFIG.rightAxis.limits);
yticks(ax, CONFIG.rightAxis.ticks);
yticklabels(ax, CONFIG.rightAxis.labels);
ax.YAxis(2).Color = CONFIG.berColor;
ylabel(ax, CONFIG.rightAxis.name, 'FontName', CONFIG.fontName, ...
    'FontSize', CONFIG.labelFontSize, 'Color', CONFIG.berColor);

%% 5. Format axes, grid, and legend
xlim(ax, [-CONFIG.xMargin, CONFIG.maxDistance + CONFIG.xMargin]);
xticks(ax, CONFIG.xTicks);
xticklabels(ax, string(CONFIG.xTicks));
xlabel(ax, 'Hamming distance', 'FontName', CONFIG.fontName, ...
    'FontSize', CONFIG.xLabelFontSize, 'Color', 'k');

set(ax, 'FontName', CONFIG.fontName, 'FontSize', CONFIG.tickFontSize, ...
    'LineWidth', 1.2, 'XGrid', 'on', 'YGrid', 'on', 'XColor', 'k');
ax.GridLineStyle = '--'; ax.GridColor = [0.75 0.75 0.75]; ax.GridAlpha = 0.55;
ax.Layer = 'bottom';
pbaspect(ax, [1.2 1 1]);
ax.XLabel.Units = 'normalized'; ax.XLabel.Position(2) = -0.10;

lgd = legend(ax, [legend0 legend1 lineHandle], CONFIG.legendNames, ...
    'Location', CONFIG.legendLocation, 'Box', 'off', 'Color', 'none', ...
    'EdgeColor', 'none', 'FontSize', CONFIG.legendFontSize, ...
    'Interpreter', 'tex', 'TextColor', 'k', 'FontName', CONFIG.fontName);
lgd.ItemTokenSize = [20 10];

%% 6. Export vector PDF
pdfPath = fullfile(scriptDir, 'figure11a.pdf');
exportgraphics(figP, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
crop_pdf(pdfPath);
close(figP);
fprintf('[Fig11a] Saved vector PDF: %s\n', pdfPath);

%% Local step-fill helper
function localDrawStepArea(ax, edges, heights, color, edgeLineWidth, faceAlpha)
    heights = heights(:).';
    positive = heights > 0;
    if ~any(positive), return; end
    starts = find(positive & [true, ~positive(1:end-1)]);
    ends   = find(positive & [~positive(2:end), true]);
    for group = 1:numel(starts)
        idx   = starts(group):ends(group);
        lineX = zeros(1, 2 * numel(idx));
        lineY = zeros(1, 2 * numel(idx));
        for k = 1:numel(idx)
            bin = idx(k);
            lineX(2 * k - 1:2 * k) = edges(bin:bin + 1);
            lineY(2 * k - 1:2 * k) = heights(bin);
        end
        leftX  = edges(idx(1));
        rightX = edges(idx(end) + 1);
        fill(ax, [lineX, rightX, leftX], [lineY, 0, 0], color, ...
            'FaceAlpha', faceAlpha, 'EdgeColor', 'none', 'HandleVisibility', 'off');
        plot(ax, [leftX, lineX, rightX], [0, lineY, 0], ...
            'Color', color, 'LineWidth', edgeLineWidth, 'LineStyle', '-', ...
            'Marker', 'none', 'HandleVisibility', 'off');
        if group < numel(starts)
            plot(ax, [edges(idx(end) + 1), edges(starts(group + 1))], [0, 0], ...
                'Color', color, 'LineWidth', edgeLineWidth, 'LineStyle', '-', ...
                'Marker', 'none', 'HandleVisibility', 'off');
        end
    end
end

% Fig. 10(b): Viterbi-selected valid BCC sequence (52-bit) Hamming-distance distribution.
% Reads results/figure10b_pmf.csv and exports figure10b.pdf.

clear; close all; clc;

scriptDir = fileparts(mfilename('fullpath'));
addpath(fullfile(fileparts(scriptDir), 'src'));
dataPath = fullfile(scriptDir, 'results', 'figure10b_pmf.csv');
if ~isfile(dataPath)
    error('Cannot find %s. Run run_fig10 first.', dataPath);
end

data = readtable(dataPath);
pmf0 = data.tagbit0_probability(:).';
pmf1 = data.tagbit1_probability(:).';

figWidthInches      = 6.5;
figHeightInches     = 4.8;
labelFontSize       = 26;
xLabelFontSize      = 22;
tickFontSize        = 22;
legendFontSize      = 20;
annotationFontSize  = 22;
annotationLineWidth = 2.2;
separableColor      = [0.10 0.45 0.15];
fontName            = 'Helvetica';
edgeLineWidth       = 3.0;
maxDistance         = 52;
xMargin             = 1.5;
colors              = [0.00 0.45 0.74; 0.85 0.33 0.10];

figP = figure('Color', [1 1 1], 'Units', 'inches', ...
    'Position', [1 1 figWidthInches figHeightInches]);
if isprop(figP, 'Theme'), figP.Theme = 'light'; end
set(figP, 'PaperUnits', 'inches', 'PaperPositionMode', 'manual', ...
    'PaperPosition', [0 0 figWidthInches figHeightInches], ...
    'PaperSize', [figWidthInches figHeightInches]);
ax = axes('Parent', figP, 'Color', [1 1 1], ...
    'Units', 'normalized', 'Position', [0.14 0.16 0.72 0.72]);
if isprop(ax, 'Toolbar'), ax.Toolbar.Visible = 'off'; end
hold(ax, 'on');
box(ax, 'on');

edges = -0.5:1:(maxDistance + 0.5);
h0 = localDrawStepArea(ax, edges, pmf0, colors(1, :), edgeLineWidth);
h1 = localDrawStepArea(ax, edges, pmf1, colors(2, :), edgeLineWidth);

xlim(ax, [-xMargin, maxDistance + xMargin]);
ylim(ax, [0 1]);
xticks(ax, 0:13:52);
xticklabels(ax, {'0', '13', '26', '39', '52'});
yticks(ax, 0:0.2:1);
yticklabels(ax, {'0', '0.2', '0.4', '0.6', '0.8', '1'});
set(ax, 'FontName', fontName, 'FontSize', tickFontSize, 'LineWidth', 1.2, ...
    'XGrid', 'on', 'YGrid', 'on', 'XColor', 'k', 'YColor', 'k');
ax.GridLineStyle = '--';
ax.GridColor = [0.75 0.75 0.75];
ax.GridAlpha = 0.55;
ax.Layer = 'bottom';
pbaspect(ax, [1.2 1 1]);

xlabel(ax, 'Hamming distance', 'FontName', fontName, 'FontSize', xLabelFontSize, 'Color', 'k');
ax.XLabel.Units = 'normalized';
ax.XLabel.Position(2) = -0.10;
ylabel(ax, 'Probability', 'FontName', fontName, 'FontSize', labelFontSize, 'Color', 'k');

legend(ax, [h0 h1], {'Tag bit = 0', 'Tag bit = 1'}, ...
    'Location', 'north', 'Box', 'off', 'Color', 'none', 'EdgeColor', 'none', ...
    'FontName', fontName, 'FontSize', legendFontSize, 'Interpreter', 'tex', 'TextColor', 'k');

xLeft = 8.0;
xRight = 44.0;
shapeCenterY = 0.13;
arrowHeadLength = 1.5;
arrowHeadHalfHeight = 0.035;
plot(ax, [xLeft xRight], [shapeCenterY shapeCenterY], ...
    'Color', separableColor, 'LineWidth', annotationLineWidth, 'HandleVisibility', 'off');
patch(ax, [xLeft, xLeft + arrowHeadLength, xLeft + arrowHeadLength], ...
    [shapeCenterY, shapeCenterY + arrowHeadHalfHeight, shapeCenterY - arrowHeadHalfHeight], ...
    separableColor, 'EdgeColor', separableColor, 'LineWidth', annotationLineWidth, 'HandleVisibility', 'off');
patch(ax, [xRight, xRight - arrowHeadLength, xRight - arrowHeadLength], ...
    [shapeCenterY, shapeCenterY + arrowHeadHalfHeight, shapeCenterY - arrowHeadHalfHeight], ...
    separableColor, 'EdgeColor', separableColor, 'LineWidth', annotationLineWidth, 'HandleVisibility', 'off');
text(ax, (xLeft + xRight) / 2, 0.29, 'Separable', ...
    'Color', separableColor, 'FontName', fontName, 'FontSize', annotationFontSize, ...
    'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', 'HandleVisibility', 'off');

pdfPath = fullfile(scriptDir, 'figure10b.pdf');
exportgraphics(figP, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
crop_pdf(pdfPath);
close(figP);
fprintf('[Fig10b] Saved %s\n', pdfPath);

function hFirst = localDrawStepArea(ax, edges, heights, color, edgeLineWidth)
    positive = heights > 0;
    hFirst = patch(ax, NaN, NaN, color, 'FaceAlpha', 0.35, ...
        'EdgeColor', color, 'LineWidth', edgeLineWidth);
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
            'FaceAlpha', 0.35, 'EdgeColor', 'none', 'HandleVisibility', 'off');
        plot(ax, [leftX, lineX, rightX], [0, lineY, 0], ...
            'Color', color, 'LineWidth', edgeLineWidth, 'HandleVisibility', 'off');
        if group < numel(starts)
            plot(ax, [edges(idx(end) + 1), edges(starts(group + 1))], [0, 0], ...
                'Color', color, 'LineWidth', edgeLineWidth, 'HandleVisibility', 'off');
        end
    end
end

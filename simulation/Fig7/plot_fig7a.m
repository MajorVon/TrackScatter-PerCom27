% Fig. 7(a): Coding-domain similarity across modulation orders.
% Reads results/figure7_similarity_results.mat and exports figure7a.pdf.

clear; close all; clc;

scriptDir = fileparts(mfilename('fullpath'));
addpath(fullfile(fileparts(scriptDir), 'src'));
matPath = fullfile(scriptDir, 'results', 'figure7_similarity_results.mat');
if ~isfile(matPath)
    error('Cannot find %s. Run run_fig7 first.', matPath);
end

load(matPath, 'results');
values = results.modulation;
labels = {'BPSK', 'QPSK', '16-QAM', '64-QAM'};

packetMedian = arrayfun(@(r) r.packetSummary.median, values);
packetLow    = arrayfun(@(r) r.packetSummary.p05, values);
packetHigh   = arrayfun(@(r) r.packetSummary.p95, values);
symbolMedian = arrayfun(@(r) r.symbolSummary.median, values);
symbolLow    = arrayfun(@(r) r.symbolSummary.p05, values);
symbolHigh   = arrayfun(@(r) r.symbolSummary.p95, values);

colors         = [0.00 0.45 0.74; 0.40 0.65 0.68];
labelFontSize  = 24;
tickFontSize   = 20;
xTickFontSize  = 18;
legendFontSize = labelFontSize;
ylabelFontSize = labelFontSize;

fig = figure('Color', [1 1 1], 'Units', 'inches', ...
    'Position', [1 1 6.5 4.8], 'InvertHardcopy', 'off');
if isprop(fig, 'Theme'), fig.Theme = 'light'; end
set(fig, 'PaperUnits', 'inches', 'PaperPosition', [0 0 6.5 4.8], ...
    'PaperSize', [6.5 4.8]);
ax = axes('Parent', fig, 'Color', [1 1 1], 'Units', 'normalized', ...
    'Position', [0.15 0.27 0.78 0.63]);
if isprop(ax, 'Toolbar'), ax.Toolbar.Visible = 'off'; end
hold(ax, 'on');
box(ax, 'on');

x = 1:numel(values);
barWidth = 0.32;
barOffset = barWidth / 2;
b1 = bar(ax, x - barOffset, packetMedian, barWidth, ...
    'FaceColor', colors(1, :), 'EdgeColor', 'k', 'LineWidth', 0.9);
b2 = bar(ax, x + barOffset, symbolMedian, barWidth, ...
    'FaceColor', colors(2, :), 'EdgeColor', 'k', 'LineWidth', 0.9);
errorbar(ax, x - barOffset, packetMedian, packetMedian - packetLow, ...
    packetHigh - packetMedian, 'k', 'LineStyle', 'none', ...
    'LineWidth', 1.2, 'CapSize', 7, 'HandleVisibility', 'off');
errorbar(ax, x + barOffset, symbolMedian, symbolMedian - symbolLow, ...
    symbolHigh - symbolMedian, 'k', 'LineStyle', 'none', ...
    'LineWidth', 1.2, 'CapSize', 7, 'HandleVisibility', 'off');

xlim(ax, [0.5 numel(values) + 0.5]);
ylim(ax, [0 100]);
xticks(ax, x);
xticklabels(ax, repmat({''}, 1, numel(x)));
xtickangle(ax, 0);
yticks(ax, 0:20:100);
ylabel(ax, 'Similarity (%)', 'FontSize', ylabelFontSize, 'Color', 'k');
set(ax, 'FontName', 'Times New Roman', 'FontSize', tickFontSize, ...
    'LineWidth', 1.2, 'XGrid', 'on', 'YGrid', 'on', ...
    'XColor', 'k', 'YColor', 'k', 'Box', 'on');
ax.XAxis.FontSize = xTickFontSize;
ax.YLabel.FontSize = ylabelFontSize;
ax.GridLineStyle = '--';
ax.GridColor = [0.75 0.75 0.75];
ax.GridAlpha = 0.55;
ax.Layer = 'bottom';
for k = 1:numel(x)
    labelText = labels{k};
    if k == 4
        labelText = [' ' labelText]; %#ok<AGROW>
    end
    xNorm = (x(k) - ax.XLim(1)) / diff(ax.XLim);
    text(ax, xNorm, -0.055, labelText, 'Units', 'normalized', ...
        'HorizontalAlignment', 'center', 'VerticalAlignment', 'top', ...
        'FontName', 'Times New Roman', 'FontSize', xTickFontSize, ...
        'Color', 'k', 'Interpreter', 'none', 'Clipping', 'off');
end
pbaspect(ax, [1.2 1 1]);

lgd = legend(ax, [b1 b2], {'Packet-level', 'Symbol-level'}, ...
    'Location', 'east', 'Box', 'on', 'NumColumns', 1, ...
    'Color', [1 1 1], 'EdgeColor', [0.5 0.5 0.5], ...
    'FontSize', legendFontSize, 'TextColor', 'k');
lgd.ItemTokenSize = [20 10];

pdfPath = fullfile(scriptDir, 'figure7a.pdf');
exportgraphics(fig, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
crop_pdf(pdfPath);
close(fig);
fprintf('[Fig7a] Saved %s\n', pdfPath);

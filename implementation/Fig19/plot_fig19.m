function plot_fig19(summaryPath)
%PLOT_FIG19 Plot Fig. 19 directly from measured fair timing results.
%
% Reads results/timing_fair/fig19_fair_summary.csv and writes vector
% figure19.pdf in Fig19 root.

fig19Dir = fileparts(mfilename('fullpath'));
if nargin < 1 || isempty(summaryPath)
    summaryPath = fullfile(fig19Dir, 'results', 'timing_fair', 'fig19_fair_summary.csv');
end
if ~isfile(summaryPath)
    error('Fig19:MissingSummary', 'Measured tag-region summary not found: %s', summaryPath);
end

data = readtable(summaryPath, 'TextType', 'string');
data = data(data.tag_bits >= 2 & data.tag_bits <= 8, :);
data = data(~isnan(data.decode_time_s) & data.decode_time_s > 0, :);

methodNames = ["R2D", "PD", "RapidRider", "FreeRider", "TwoferScatter"];
labels = {'R2D', 'PD', 'RapidRider', 'FreeRider', ...
    sprintf('Twofer-\nscatter')};
colors = [ ...
    0.00 0.45 0.74; ...
    0.00 0.45 0.74; ...
    0.90 0.62 0.00; ...
    0.85 0.33 0.10; ...
    0.49 0.18 0.56];
markers = {'+', 's', '^', 'x', 'o'};
lineStyles = {'-', '-.', '--', '-', '-'};
labelFontSize = 32;
yLabelFontSize = 29;
tickFontSize = 30;
legendFontSize = 22;

fig = figure('Color', [1 1 1], 'Position', [150 160 900 600]);
if isprop(fig, 'Theme'), fig.Theme = 'light'; end
ax = axes('Parent', fig, 'Color', [1 1 1]);
if isprop(ax, 'Toolbar')
    ax.Toolbar.Visible = 'off';
end
hold(ax, 'on');
box(ax, 'on');

h = gobjects(numel(methodNames), 1);
validMask = false(numel(methodNames), 1);
for k = 1:numel(methodNames)
    mask = data.method == methodNames(k);
    if ~any(mask)
        continue;
    end
    validMask(k) = true;
    [x, order] = sort(data.tag_bits(mask));
    y = data.decode_time_s(mask);
    y = y(order);
    h(k) = plot(ax, x, y, [lineStyles{k} markers{k}], ...
        'Color', colors(k,:), 'MarkerEdgeColor', colors(k,:), ...
        'LineWidth', 3, 'MarkerSize', 12, ...
        'MarkerFaceColor', colors(k,:));
end

xlabel(ax, 'Number of tag bits', 'FontSize', labelFontSize, 'Color', 'k');
ylabel(ax, 'Decoding time (s)', 'FontSize', yLabelFontSize, 'Color', 'k');

yMinPow = -5;
yMaxPow = 1;

xlim(ax, [1.5, 8.5]);
xticks(ax, 2:8);
set(ax, 'YScale', 'log');
ylim(ax, [10^yMinPow, 10^yMaxPow]);

tickPows = yMinPow:2:yMaxPow;
yticks(ax, 10 .^ tickPows);
tickLabels = arrayfun(@(p) sprintf('10^{%d}', p), tickPows, 'UniformOutput', false);
tickLabels{1} = '';
yticklabels(ax, tickLabels);

set(ax, 'FontSize', tickFontSize, 'LineWidth', 1.2, ...
    'XGrid', 'on', 'YGrid', 'on', 'YMinorGrid', 'on', ...
    'XColor', 'k', 'YColor', 'k', ...
    'TickLabelInterpreter', 'tex');
ax.XMinorGrid = 'off';
ax.YMinorGrid = 'on';
ax.GridLineStyle = '--';
ax.GridColor = [0.75 0.75 0.75];
ax.GridAlpha = 0.55;
ax.MinorGridLineStyle = ':';
ax.MinorGridColor = [0.70 0.70 0.70];
ax.MinorGridAlpha = 0.6;
ax.Layer = 'bottom';
ax.Position = [0.14 0.23 0.82 0.68];
pbaspect(ax, [1.35 1 1]);

text(ax, -0.04, 0.01, sprintf('10^{%d}', tickPows(1)), ...
    'Units', 'normalized', 'HorizontalAlignment', 'right', ...
    'VerticalAlignment', 'middle', 'FontSize', tickFontSize, ...
    'Color', 'k', 'Interpreter', 'tex', 'Clipping', 'off');

if validMask(1)
    uistack(h(1), 'top');
end

lgd = legend(ax, h(validMask), labels(validMask), ...
    'Location', 'northwest', 'Box', 'off', ...
    'Color', 'none', 'EdgeColor', 'none', ...
    'FontSize', legendFontSize, 'TextColor', 'k');
legendText = findobj(lgd, 'Type', 'text');
set(legendText, 'HorizontalAlignment', 'left');

pdfPath = fullfile(fig19Dir, 'figure19.pdf');
exportgraphics(fig, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
fprintf('FIG19_TAG_REGION_PLOT_DONE summary=%s pdf=%s\n', summaryPath, pdfPath);
close(fig);
end

% Fig. 2(a): Dual-receiver post-FEC XOR BER vs SNR.
% Render vector PDF figure2a.pdf from results/fig2a_symbol_level_xor_ber_vs_snr.csv.

clear; close all; clc;

%% ========================================================================
%% Figure style configuration
%% ========================================================================
CONFIG.figurePosition  = [200, 200, 700, 500];
CONFIG.labelFontSize   = 32;
CONFIG.tickFontSize    = 30;

CONFIG.barWidthRatio   = 0.72;
CONFIG.barColor        = [0.30 0.60 0.90];
CONFIG.barEdgeColor    = 'k';
CONFIG.barLineWidth    = 0.9;
CONFIG.errorBarWidth   = 1.4;
CONFIG.capSize         = 8;

CONFIG.yUpperMin       = 0.5;
CONFIG.yTickStep       = 0.1;
%% ========================================================================

%% 1. Load data
expDir = fileparts(mfilename('fullpath'));
addpath(fullfile(fileparts(expDir), 'src'));
dataPath = fullfile(expDir, 'results', 'fig2a_symbol_level_xor_ber_vs_snr.csv');
if ~isfile(dataPath)
    error('Missing result file: %s. Run run_fig2a first.', dataPath);
end

rows = readtable(dataPath);
[SNRs, order] = sort(rows.SNR(:).');
tagBER    = rows.tagBER(order).';
numTrials = rows.numTrials(order).';
tagLen    = rows.tagLen(order).';

if ismember('packetDetectFailRate', rows.Properties.VariableNames)
    evaluatedPackets = numTrials .* (1 - rows.packetDetectFailRate(order).');
else
    evaluatedPackets = numTrials;
end
tagBERStdErr = sqrt(tagBER .* (1 - tagBER) ./ max(1, evaluatedPackets .* tagLen));

%% 2. Configure figure and axes
fig = figure('Color', [1 1 1], 'Position', CONFIG.figurePosition);
if isprop(fig, 'Theme'), fig.Theme = 'light'; end
ax = axes('Parent', fig, 'Color', [1 1 1]);
hold(ax, 'on'); box(ax, 'on');
if isprop(ax, 'Toolbar'), ax.Toolbar.Visible = 'off'; end

%% 3. Plot data series
bar(ax, SNRs, tagBER, CONFIG.barWidthRatio, ...
    'FaceColor', CONFIG.barColor, 'EdgeColor', CONFIG.barEdgeColor, ...
    'LineWidth', CONFIG.barLineWidth);
errorbar(ax, SNRs, tagBER, tagBERStdErr, 'k', ...
    'LineStyle', 'none', 'LineWidth', CONFIG.errorBarWidth, ...
    'CapSize', CONFIG.capSize, 'HandleVisibility', 'off');

%% 4. Format axes, grid, and legend
xStep = median(diff(SNRs));
xlim(ax, [min(SNRs) - 0.75 * xStep, max(SNRs) + 0.75 * xStep]);
xticks(ax, SNRs);
xticklabels(ax, arrayfun(@num2str, SNRs, 'UniformOutput', false));

yUpper = max(CONFIG.yUpperMin, ceil(max(tagBER + tagBERStdErr) * 10) / 10);
ylim(ax, [0, yUpper]);
yticks(ax, 0:CONFIG.yTickStep:yUpper);

xlabel(ax, 'SNR (dB)', 'FontSize', CONFIG.labelFontSize, 'Color', 'k');
ylabel(ax, 'BER', 'FontSize', CONFIG.labelFontSize, 'Color', 'k');

set(ax, 'FontSize', CONFIG.tickFontSize, 'LineWidth', 1.2, ...
    'XGrid', 'on', 'YGrid', 'on', 'XColor', 'k', 'YColor', 'k', 'Box', 'on');
ax.GridLineStyle = '--'; ax.GridColor = [0.75 0.75 0.75]; ax.GridAlpha = 0.7;
ax.Layer = 'bottom';
hold(ax, 'off');

%% 5. Export vector PDF
pdfPath = fullfile(expDir, 'figure2a.pdf');
exportgraphics(fig, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
crop_pdf(pdfPath);
close(fig);
fprintf('[Fig2a] Saved vector PDF: %s\n', pdfPath);

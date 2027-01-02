% Table 1: Render the generated MCS 0--7 path metrics as a standalone PDF table.
% Render vector PDF table1.pdf from results/table1_bcc_mask_metrics.csv.

clear; close all; clc;

%% ========================================================================
%% Figure style configuration
%% ========================================================================
CONFIG.figWidthInches  = 9.2;
CONFIG.figHeightInches = 3.4;
CONFIG.fontName        = 'Times New Roman';
CONFIG.titleFontSize   = 12;
CONFIG.headerFontSize  = 13;
CONFIG.bodyFontSize    = 13;

CONFIG.colX            = [0.055, 0.21, 0.37, 0.585, 0.85];
CONFIG.headers         = {'MCS', 'Modulation', 'Rate', sprintf('Per-subcarrier\nmask'), sprintf('Min. Path\nmetric')};
CONFIG.titleText       = {'TABLE I', 'Minimum Viterbi path metric across MCS 0-7 under single-symbol codeword translation.'};
%% ========================================================================

%% 1. Load data
scriptDir = fileparts(mfilename('fullpath'));
addpath(fullfile(fileparts(scriptDir), 'src'));
dataPath = fullfile(scriptDir, 'results', 'table1_bcc_mask_metrics.csv');
if ~isfile(dataPath)
    error('Missing result file: %s. Run run_table1 first.', dataPath);
end

options = detectImportOptions(dataPath, 'TextType', 'string');
options = setvartype(options, {'Modulation','Rate','MaskPattern'}, 'string');
data = readtable(dataPath, options);
data = sortrows(data, 'MCS');

%% 2. Configure figure and axes
fig = figure('Color', 'white', 'Units', 'inches', ...
    'Position', [1 1 CONFIG.figWidthInches CONFIG.figHeightInches], 'InvertHardcopy', 'off');
if isprop(fig, 'Theme'), fig.Theme = 'light'; end
ax = axes('Parent', fig, 'Position', [0.02 0.03 0.96 0.94], ...
    'Color', 'white', 'XColor', 'k', 'YColor', 'k');
hold(ax, 'on'); axis(ax, [0 1 0 1]); axis(ax, 'off');

%% 3. Render table title and header rules
text(ax, 0.5, 0.965, CONFIG.titleText, ...
    'HorizontalAlignment', 'center', 'VerticalAlignment', 'top', ...
    'FontName', CONFIG.fontName, 'FontSize', CONFIG.titleFontSize, ...
    'Color', 'k', 'Interpreter', 'none');

line(ax, [0.015 0.985], [0.805 0.805], 'Color', 'k', 'LineWidth', 1.2);

for col = 1:numel(CONFIG.colX)
    text(ax, CONFIG.colX(col), 0.735, CONFIG.headers{col}, ...
        'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
        'FontName', CONFIG.fontName, 'FontSize', CONFIG.headerFontSize, ...
        'Color', 'k', 'Interpreter', 'none');
end

line(ax, [0.015 0.985], [0.665 0.665], 'Color', 'k', 'LineWidth', 0.8);

%% 4. Populate table rows
y = linspace(0.615, 0.095, height(data));
for row = 1:height(data)
    values = {sprintf('%d', data.MCS(row)), char(data.Modulation(row)), ...
        char(data.Rate(row)), char(data.MaskPattern(row)), ...
        sprintf('%d', data.PacketMinPathMetric(row))};
    for col = 1:numel(CONFIG.colX)
        text(ax, CONFIG.colX(col), y(row), values{col}, ...
            'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
            'FontName', CONFIG.fontName, 'FontSize', CONFIG.bodyFontSize, ...
            'Color', 'k', 'Interpreter', 'none');
    end
end

line(ax, [0.015 0.985], [0.045 0.045], 'Color', 'k', 'LineWidth', 1.2);

%% 5. Export vector PDF
pdfPath = fullfile(scriptDir, 'table1.pdf');
exportgraphics(fig, pdfPath, 'ContentType', 'vector', 'BackgroundColor', 'white');
crop_pdf(pdfPath);
close(fig);
fprintf('[Table1] Saved vector PDF: %s\n', pdfPath);

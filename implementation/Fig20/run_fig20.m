function results = run_fig20(capturesCsv, outputDir, autoPlot)
% =========================================================================
% Default configuration (override via function arguments)
% =========================================================================
default_capturesCsv = 'scripts/captures.csv'; % Capture configuration CSV path
default_outputDir   = 'results';              % Output results directory
default_autoPlot    = true;                   % Automatically render vector PDF after processing
% =========================================================================

    figDir = fileparts(mfilename('fullpath'));
    if nargin < 1 || isempty(capturesCsv)
        capturesCsv = fullfile(figDir, default_capturesCsv);
    elseif ~isfile(capturesCsv)
        capturesCsv = fullfile(figDir, capturesCsv);
    end
    if nargin < 2 || isempty(outputDir)
        outputDir = fullfile(figDir, default_outputDir);
    end
    if nargin < 3 || isempty(autoPlot)
        autoPlot = default_autoPlot;
    end

    addpath(fullfile(figDir, 'scripts'));
    srcDir = fullfile(fileparts(figDir), 'src');
    addpath(srcDir);

    fprintf('=========================================================================\n');
    fprintf('  [Fig20 Throughput & BER vs. Tx-to-Tag Distance] Config: %s\n', capturesCsv);
    fprintf('=========================================================================\n');

    results = process_fig20(figDir, capturesCsv, outputDir);

    if autoPlot
        fprintf('\n-------------------------------------------------------------------------\n');
        fprintf('  [Fig20 Plot] Rendering figure20.pdf...\n');
        try
            if ~strcmp(char(java.io.File(outputDir).getCanonicalPath()), char(java.io.File(fullfile(figDir, 'results')).getCanonicalPath()))
                error('Custom result directories require explicitly loading their CSVs for plotting.');
            end
            localPlot(fullfile(figDir, 'plot_fig20.m'));
            fprintf('  [Fig20 Done] Saved figure20.pdf.\n');
        catch ME
            fprintf('  [Fig20 Warning] Plotting skipped or failed: %s\n', ME.message);
        end
    end
    fprintf('=========================================================================\n');
end

function localPlot(scriptPath)
    run(scriptPath);
end

function results = run_fig11(capturesCsv, outputDir, autoPlot)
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
    fprintf('  [Fig11 COTS NIC Hamming PMF & BER Evaluation] Config: %s\n', capturesCsv);
    fprintf('=========================================================================\n');

    results = process_fig11(figDir, capturesCsv, outputDir);

    if autoPlot && ~isempty(results)
        fprintf('\n-------------------------------------------------------------------------\n');
        fprintf('  [Fig11 Plot] Rendering figure11a.pdf and figure11b.pdf...\n');
        try
            if ~strcmp(char(java.io.File(outputDir).getCanonicalPath()), char(java.io.File(fullfile(figDir,'results')).getCanonicalPath()))
                error('Custom result directories require explicitly loading their CSVs for plotting.');
            end
            localPlot(fullfile(figDir,'plot_fig11a.m'));
            localPlot(fullfile(figDir,'plot_fig11b.m'));
            fprintf('  [Fig11 Done] Saved figure11a.pdf and figure11b.pdf.\n');
        catch ME
            fprintf('  [Fig11 Warning] Plotting skipped or failed: %s\n', ME.message);
        end
    end
    fprintf('=========================================================================\n');
end

function localPlot(scriptPath)
% Isolate plotting scripts that use clear from the processing workspace.
run(scriptPath);
end

function summaryTbl = run_fig19(tagLengths, numSamples, methods, options)
%RUN_FIG19 Run the Fig. 19 fair decoding-latency benchmark and render figure19.pdf.
    fig19Dir = fileparts(mfilename('fullpath'));
    scriptsDir = fullfile(fig19Dir, 'scripts');
    addpath(fig19Dir, scriptsDir);

    if nargin < 1, tagLengths = []; end
    if nargin < 2, numSamples = []; end
    if nargin < 3, methods = []; end
    if nargin < 4, options = struct(); end

    summaryTbl = benchmark_fig19_fair(tagLengths, numSamples, methods, options);
    if ~isfield(options, 'saveResults') || options.saveResults
        plot_fig19(fullfile(fig19Dir, 'results', 'timing_fair', 'fig19_fair_summary.csv'));
    end
end

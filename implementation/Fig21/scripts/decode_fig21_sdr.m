function result = decode_fig21_sdr(iqFile, cfg, varargin)
%DECODE_FIG21_SDR Thin wrapper delegating to implementation/src/decode_sdr_frontend.
    figDir = fileparts(fileparts(mfilename('fullpath')));
    srcDir = fullfile(fileparts(figDir), 'src');
    addpath(srcDir);
    result = decode_sdr_frontend(iqFile, cfg, varargin{:});
end

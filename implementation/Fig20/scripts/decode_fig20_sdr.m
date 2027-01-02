function result = decode_fig20_sdr(iqFile, cfg, varargin)
%DECODE_FIG20_SDR Thin wrapper delegating to implementation/src/decode_sdr_frontend.
    figDir = fileparts(fileparts(mfilename('fullpath')));
    srcDir = fullfile(fileparts(figDir), 'src');
    addpath(srcDir);
    result = decode_sdr_frontend(iqFile, cfg, varargin{:});
end

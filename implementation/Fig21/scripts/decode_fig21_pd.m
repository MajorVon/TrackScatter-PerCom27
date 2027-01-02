function [bitsCell, tagDataCell, eqDataSym, varargout] = decode_fig21_pd( ...
    rxHTData, chanEst, noiseVarEst, cfgHT, N_tbps, startSymbolInd, tagData_len, varargin)
%DECODE_FIG21_PD Thin wrapper delegating to implementation/src/decode_pd_core.
    figDir = fileparts(fileparts(mfilename('fullpath')));
    srcDir = fullfile(fileparts(figDir), 'src');
    addpath(srcDir);
    [bitsCell, tagDataCell, eqDataSym, varargout{1:nargout-3}] = decode_pd_core( ...
        rxHTData, chanEst, noiseVarEst, cfgHT, N_tbps, startSymbolInd, tagData_len, varargin{:});
end

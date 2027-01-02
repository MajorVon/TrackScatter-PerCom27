function [bitsCell, tagDataCell, eqDataSym, varargout] = wlanHTDataRecoverRecodeToDecode( ...
    rxRef, rxBsc, cfgHT, N_tbps, startSymbolInd, tagData_len, varargin)
%RecodeToDecode Decode tag bits from two receiver observations.
%
%   This decoder models the two-COTS-receiver design. One receiver observes
%   the reference WiFi packet and the other observes the backscatter packet.
%   Both observations are first decoded by the standard soft HT data
%   receiver, then re-encoded into the same BCC coded-bit domain. Each tag
%   block is decided by comparing the no-flip and flip-back Hamming
%   distances between the two re-encoded codewords.
%
%   RXREF and RXBSC are receiver structs with fields htdata, chanEstHTLTF,
%   and nVarHT. This keeps the COTS RecodeToDecode interface explicit even when both
%   receivers are configured with the same channel condition in simulation.

%#codegen

narginchk(6, 22);
nargoutchk(0, 4);

validateattributes(cfgHT, {'wlanHTConfig'}, {'scalar'}, mfilename, 'HT-Mixed format configuration object');
s = validateConfig(cfgHT, 'MCS');

validateattributes(N_tbps, {'double'}, {'scalar','positive','integer'}, 'N_tbps', 'symbols per tag bit');
validateattributes(startSymbolInd, {'double'}, {'scalar','nonnegative','integer'}, 'startSymbolInd', 'tag start symbol index');
validateattributes(tagData_len, {'double'}, {'scalar','nonnegative','integer'}, 'tagData_len', 'tag data length');
validateReceiverStruct(rxRef, 'rxRef');
validateReceiverStruct(rxBsc, 'rxBsc');

mcsTable   = wlan.internal.getRateTable(cfgHT);
numSS      = mcsTable.Nss;
numCBPS    = mcsTable.NCBPS;
rate       = mcsTable.Rate;
numOFDMSym = s.NumDataSymbols;

coder.internal.errorIf(startSymbolInd >= numOFDMSym, 'wlan:wlanHTDataRecover:InvalidTagStartSymbol');
coder.internal.errorIf(~strcmp(cfgHT.ChannelCoding, 'BCC'), 'wlan:wlanHTDataRecoverPair:OnlyBCC');
coder.internal.errorIf(rate ~= 1/2, 'wlan:wlanHTDataRecoverPair:OnlyRateHalf');

if cfgHT.PSDULength == 0
    bitsCell = {zeros(0, 1, 'int8')};
    tagDataCell = {zeros(0, 1, 'int8')};
    eqDataSym = struct( ...
        'Reference', zeros(mcsTable.NSD, 0, numSS), ...
        'Backscatter', zeros(mcsTable.NSD, 0, numSS));
    if nargout > 3
        varargout{1} = struct();
    end
    return;
end

[scramInit, filteredVarargin] = parseRecodeToDecodeInputs(varargin{:});

[bitsRef, eqRef] = wlanHTDataRecoverStandSoftDecoder( ...
    rxRef.htdata, rxRef.chanEstHTLTF, rxRef.nVarHT, cfgHT, filteredVarargin{:});
[bitsBsc, eqBsc] = wlanHTDataRecoverStandSoftDecoder( ...
    rxBsc.htdata, rxBsc.chanEstHTLTF, rxBsc.nVarHT, cfgHT, filteredVarargin{:});

codeRef = localEncodePsduToCodeword(bitsRef, scramInit, mcsTable);
codeBsc = localEncodePsduToCodeword(bitsBsc, scramInit, mcsTable);

[tagHat, metricInfo] = localDecodeTagByPairDistance( ...
    codeRef, codeBsc, N_tbps, startSymbolInd, tagData_len, numCBPS);

bitsCell = {int8(bitsBsc(:))};
tagDataCell = {tagHat};
eqDataSym = struct('Reference', eqRef, 'Backscatter', eqBsc);

if nargout > 3
    info = metricInfo;
    info.bitsReference = int8(bitsRef(:));
    info.bitsBackscatter = int8(bitsBsc(:));
    info.scramblerInitialization = scramInit;
    varargout{1} = info;
end

end

%% ------------------------------------------------------------------------
function validateReceiverStruct(rx, name)

    validateattributes(rx, {'struct'}, {'scalar'}, mfilename, name);
    requiredFields = {'htdata', 'chanEstHTLTF', 'nVarHT'};
    for k = 1:numel(requiredFields)
        if ~isfield(rx, requiredFields{k})
            error('wlan:wlanHTDataRecoverPair:InvalidReceiver', ...
                '%s must contain field %s', name, requiredFields{k});
        end
    end
    validateattributes(rx.htdata, {'double'}, {'2d','finite'}, name, 'HT-Data field signal');
    validateattributes(rx.chanEstHTLTF, {'double'}, {'3d','finite'}, name, 'channel estimates');
    validateattributes(rx.nVarHT, {'double'}, {'real','scalar','nonnegative','finite'}, name, 'noise variance estimate');

end

%% ------------------------------------------------------------------------
function [scramInit, filteredVarargin] = parseRecodeToDecodeInputs(varargin)

    scramInit = int8(dec2bin(93, 7).' - '0');
    filteredVarargin = cell(1, numel(varargin));
    numFiltered = 0;

    k = 1;
    while k <= numel(varargin)
        if ischar(varargin{k}) && strcmpi(varargin{k}, 'ScramblerInitialization') && k+1 <= numel(varargin)
            scramInit = normalizeScramblerInitialization(varargin{k+1});
            k = k + 2;
        else
            numFiltered = numFiltered + 1;
            filteredVarargin{numFiltered} = varargin{k};
            k = k + 1;
        end
    end
    filteredVarargin = filteredVarargin(1:numFiltered);

end

function scramInit = normalizeScramblerInitialization(value)

    if isscalar(value)
        validateattributes(value, {'numeric'}, {'integer','>=',1,'<=',127}, ...
            mfilename, 'ScramblerInitialization');
        scramInit = int8(dec2bin(double(value), 7).' - '0');
    else
        validateattributes(value, {'numeric','logical'}, {'vector','numel',7}, ...
            mfilename, 'ScramblerInitialization');
        scramInit = int8(value(:) ~= 0);
    end

end

function codeBits = localEncodePsduToCodeword(psduBits, scramInit, mcsTable)

    serviceBits = zeros(16, 1, 'int8');
    scrambledData = wlanScramble(double([serviceBits; int8(psduBits(:))]), double(scramInit(:)));
    scrambledData = int8(scrambledData(:));

    tailBits = zeros(6, 1, 'int8');
    numInputBits = length(scrambledData) + length(tailBits);
    padBits = mod(-numInputBits, mcsTable.NDBPS);

    encoderInput = [scrambledData; tailBits; zeros(padBits, 1, 'int8')];
    codeBits = localBCCEncodeRateHalf(encoderInput);

end

function encoded = localBCCEncodeRateHalf(bits)

    encoded = zeros(2 * length(bits), 1, 'int8');
    state = uint8(0);

    for i = 1:length(bits)
        u = uint8(bits(i) ~= 0);
        d1 = bitand(state, 1);
        d2 = bitand(bitshift(state, -1), 1);
        d4 = bitand(bitshift(state, -3), 1);
        d5 = bitand(bitshift(state, -4), 1);
        d6 = bitand(bitshift(state, -5), 1);

        encoded(2 * i - 1) = int8(mod(double(u + d1 + d2 + d4 + d5), 2));
        encoded(2 * i) = int8(mod(double(u + d1 + d4 + d5 + d6), 2));
        state = bitand(uint8(bitshift(u, 5) + bitshift(state, -1)), 63);
    end

end

function [tagHat, info] = localDecodeTagByPairDistance( ...
    codeRef, codeBsc, N_tbps, startSymbolInd, tagData_len, numCBPS)

    bitsPerBlock = N_tbps * numCBPS;
    blockStart = startSymbolInd * numCBPS + 1;
    maxBlocks = floor((min(length(codeRef), length(codeBsc)) - blockStart + 1) / bitsPerBlock);
    actualTagLen = min(tagData_len, max(maxBlocks, 0));

    tagHat = zeros(actualTagLen, 1, 'int8');
    info.noFlipMetric = zeros(actualTagLen, 1);
    info.flipMetric = zeros(actualTagLen, 1);
    info.margin = zeros(actualTagLen, 1);
    info.actualTagLen = actualTagLen;
    info.bitsPerBlock = bitsPerBlock;
    info.blockStart = blockStart;

    for k = 1:actualTagLen
        idx = blockStart + (k - 1) * bitsPerBlock + (0:bitsPerBlock - 1);
        blkRef = codeRef(idx);
        blkBsc = codeBsc(idx);

        distance = sum(blkBsc ~= blkRef);
        threshold = bitsPerBlock / 2;

        info.noFlipMetric(k) = distance;
        info.flipMetric(k) = bitsPerBlock - distance;
        info.margin(k) = abs(double(bitsPerBlock) - 2 * double(distance));

        tagHat(k) = int8(distance >= threshold);
    end

end

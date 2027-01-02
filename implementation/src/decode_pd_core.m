function [bitsCell, tagDataCell, eqDataSym, varargout] = decode_pd_core( ...
    rxHTData, chanEst, noiseVarEst, cfgHT, N_tbps, startSymbolInd, tagData_len, varargin)
%DECODE_PD_CORE Dual-branch BCC hard-decision Pairwise Decode (PD) core.
%
%   Shared coding-domain tag recovery engine for Figs. 18, 19, 20, and 21.
%   Supports online greedy PD metric selection and RapidRider comparison mode.

narginchk(7, 23);
nargoutchk(0, 5);

if nargout > 3
    calculateCPE = true;
else
    calculateCPE = false;
end
returnMetrics = nargout > 4;

validateattributes(cfgHT, {'wlanHTConfig'}, {'scalar'}, mfilename, 'HT-Mixed format configuration object');
s = validateConfig(cfgHT, 'MCS');

validateattributes(rxHTData, {'double'}, {'2d','finite'}, 'rxHTData', 'HT-Data field signal');
validateattributes(chanEst, {'double'}, {'3d','finite'}, 'chanEst', 'channel estimates');
validateattributes(noiseVarEst, {'double'}, {'real','scalar','nonnegative','finite'}, 'noiseVarEst', 'noise variance estimate');
validateattributes(N_tbps, {'double'}, {'scalar','positive','integer'}, 'N_tbps', 'symbols per tag bit');
validateattributes(startSymbolInd, {'double'}, {'scalar','nonnegative','integer'}, 'startSymbolInd', 'tag start symbol index');
validateattributes(tagData_len, {'double'}, {'scalar','nonnegative','integer'}, 'tagData_len', 'tag data length');

numSTS     = cfgHT.NumSpaceTimeStreams;
numRx      = size(rxHTData, 2);
mcsTable   = wlan.internal.getRateTable(cfgHT);
numSS      = mcsTable.Nss;
numCBPSSI  = mcsTable.NCBPS / numSS;
numDBPS    = mcsTable.NDBPS;
rate       = mcsTable.Rate;
numOFDMSym = s.NumDataSymbols;
STBC       = numSTS - numSS;
mSTBC      = 1 + (STBC ~= 0);

coder.internal.errorIf(startSymbolInd >= numOFDMSym, 'wlan:wlanHTDataRecover:InvalidTagStartSymbol');
coder.internal.errorIf(rate ~= 1/2, 'wlan:wlanHTDataRecoverJoint:OnlyRateHalf');

if cfgHT.PSDULength == 0
    bitsCell = {zeros(0, 1, 'int8')};
    tagDataCell = {zeros(0, 1, 'int8')};
    eqDataSym  = zeros(mcsTable.NSD, 0, numSS);
    if calculateCPE
        varargout{1} = [];
    end
    if returnMetrics
        varargout{2} = struct('noFlip', zeros(0, 1, 'int32'), ...
            'flip', zeros(0, 1, 'int32'), 'decision', zeros(0, 1, 'int8'));
    end
    return;
end

% Parse capture configuration and optional arguments
captureConfig = struct();
if ~isfield(captureConfig, 'method'), captureConfig.method = "PD"; end
if ~isfield(captureConfig, 'timing_repetitions'), captureConfig.timing_repetitions = 1; end

filteredVarargin = cell(1, 0);
k = 1;
while k <= numel(varargin)
    if ischar(varargin{k}) && strcmpi(varargin{k}, 'CaptureConfig')
        captureConfig = varargin{k+1};
        k = k + 2;
    elseif ischar(varargin{k}) && strcmpi(varargin{k}, 'TagOnly') && k+1 <= numel(varargin)
        k = k + 2;
    else
        filteredVarargin{end+1} = varargin{k}; %#ok<AGROW>
        k = k + 1;
    end
end
if ~isfield(captureConfig, 'method'), captureConfig.method = "PD"; end
if ~isfield(captureConfig, 'timing_repetitions'), captureConfig.timing_repetitions = 1; end

recParams = wlan.internal.parseOptionalInputs(mfilename, filteredVarargin{:});
[cfgOFDM, dataInd, pilotInd] = wlan.internal.wlanGetOFDMConfig(cfgHT.ChannelBandwidth, cfgHT.GuardInterval, 'HT', numSTS);

numST = numel([dataInd; pilotInd]);
coder.internal.errorIf(size(chanEst, 1) ~= numST, 'wlan:wlanHTDataRecover:InvalidHTChanEst1D', numST);
coder.internal.errorIf(size(chanEst, 2) ~= numSTS, 'wlan:wlanHTDataRecover:InvalidHTChanEst2D', numSTS);
coder.internal.errorIf(size(chanEst, 3) ~= numRx, 'wlan:wlanHTDataRecover:InvalidHTChanEst3D');

chanEstData = chanEst(dataInd, :, :);
chanEstPilots = chanEst(pilotInd, :, :);

minInputLen = numOFDMSym * (cfgOFDM.FFTLength + cfgOFDM.CyclicPrefixLength);
coder.internal.errorIf(size(rxHTData, 1) < minInputLen, 'wlan:wlanHTDataRecover:ShortHTDataInput', minInputLen);

[ofdmDemodData, ofdmDemodPilots] = wlan.internal.wlanOFDMDemodulate(rxHTData(1:minInputLen, :), cfgOFDM, recParams.OFDMSymbolOffset);

if calculateCPE || strcmp(recParams.PilotPhaseTracking, 'PreEQ')
    z = 3;
    refPilots = wlan.internal.htPilots(numOFDMSym, z, cfgHT.ChannelBandwidth, numSTS);
    cpe = wlan.internal.commonPhaseErrorEstimate(ofdmDemodPilots, chanEstPilots, refPilots);
    if strcmp(recParams.PilotPhaseTracking, 'PreEQ')
        ofdmDemodData = wlan.internal.commonPhaseErrorCorrect(ofdmDemodData, cpe);
    end
    if calculateCPE
        varargout{1} = cpe.';
    end
end

if numSS < numSTS
    [eqDataSym, csiData] = wlan.internal.wlanSTBCCombine(ofdmDemodData, chanEstData, numSS, recParams.EqualizationMethod, noiseVarEst);
else
    [eqDataSym, csiData] = wlan.internal.wlanEqualize(ofdmDemodData, chanEstData, recParams.EqualizationMethod, noiseVarEst);
end

qamDemodOut = wlanConstellationDemap(eqDataSym, noiseVarEst, mcsTable.NBPSCS);
qamDemodOut = bsxfun(@times, ...
    reshape(qamDemodOut, mcsTable.NBPSCS, [], numOFDMSym, numSS), ...
    reshape(csiData, 1, [], 1, numSS));
qamDemodOut = reshape(qamDemodOut, [], numSS);

if strcmp(cfgHT.ChannelCoding, 'BCC')
    deintlvrOut = wlanBCCDeinterleave(qamDemodOut, 'VHT', numCBPSSI, cfgHT.ChannelBandwidth);
else
    error('PairwiseDecode only supports BCC channel coding');
end

streamDeparserOut = wlanStreamDeparse(deintlvrOut, mcsTable.NES, mcsTable.NCBPS, mcsTable.NBPSCS);
softLLR = -streamDeparserOut;
hardBits = (softLLR > 0);

% Run coding-domain tag decoding
repetitions = max(1, captureConfig.timing_repetitions);
elapsed = zeros(repetitions, 1);
for iteration = 1:repetitions
    clockStart = tic;
    switch string(captureConfig.method)
        case "PD"
            tag = local_pd_greedy_decode(hardBits, tagData_len, N_tbps, startSymbolInd, numCBPSSI);
        case "RapidRider"
            if N_tbps ~= 1 || startSymbolInd ~= 13 || numCBPSSI ~= 52
                error('Prototype:RapidConfiguration', 'RapidRider implementation supports r1, start=13, MCS0 only.');
            end
            seed = local_recover_rapidrider_scrambler_seed(hardBits);
            reference = local_build_rapidrider_reference(captureConfig.referenceHex, seed);
            tag = local_rapidrider_block_decode(reference, hardBits, tagData_len);
        otherwise
            tag = local_pd_greedy_decode(hardBits, tagData_len, N_tbps, startSymbolInd, numCBPSSI);
    end
    elapsed(iteration) = toc(clockStart);
end

bitsCell = {zeros(0, 1, 'int8')};
tagDataCell = {int8(tag(:))};
if nargout > 3 && ~calculateCPE
    varargout{1} = [];
end
if returnMetrics
    varargout{2} = struct('codedHardBits', logical(hardBits(:)), ...
        'decode_time_s', mean(elapsed));
end
end

%% Internal helper functions
function [tagBits, checksum] = local_pd_greedy_decode(codedBits, tagLen, ...
        nTbps, startSymbolInd, numCBPSS)
persistent edge
if isempty(edge)
    edge = buildEdgeTable();
end

codedBits = double(codedBits(:) ~= 0);
numSteps = floor(numel(codedBits) / 2);
stepsPerBlock = round(nTbps * numCBPSS / 2);
tagStartStep = round(startSymbolInd * numCBPSS / 2) + 1;
actualTagLen = min(tagLen, floor((numSteps - tagStartStep + 1) / stepsPerBlock));
if actualTagLen < 1
    tagBits = int8([]);
    checksum = 0;
    return;
end

metric = Inf(64, 1);
metric(1) = 0;
if tagStartStep > 1
    metric = viterbiForward(edge, metric, codedBits, 1, tagStartStep - 1, false);
end

tagBits = zeros(actualTagLen, 1, 'int8');
for k = 1:actualTagLen
    blockStart = tagStartStep + (k - 1) * stepsPerBlock;
    blockEnd = blockStart + stepsPerBlock - 1;
    metric0 = viterbiForward(edge, metric, codedBits, blockStart, blockEnd, false);
    metric1 = viterbiForward(edge, metric, codedBits, blockStart, blockEnd, true);
    if min(metric1) <= min(metric0)
        tagBits(k) = 1;
        metric = metric1;
    else
        tagBits(k) = 0;
        metric = metric0;
    end
end
checksum = sum(double(tagBits)) + min(metric);
end

function metric = viterbiForward(edge, metric, codedBits, firstStep, lastStep, flip)
for step = firstStep:lastStep
    rx0 = codedBits(2 * step - 1);
    rx1 = codedBits(2 * step);
    if flip
        rx0 = 1 - rx0;
        rx1 = 1 - rx1;
    end
    branch = double(edge.e0 ~= rx0) + double(edge.e1 ~= rx1);
    candidate = metric(edge.from) + branch;
    nextMetric = Inf(64, 1);
    for k = 1:numel(edge.from)
        target = edge.to(k);
        if candidate(k) < nextMetric(target)
            nextMetric(target) = candidate(k);
        end
    end
    metric = nextMetric;
end
end

function edge = buildEdgeTable()
edge.from = zeros(128, 1);
edge.to = zeros(128, 1);
edge.e0 = zeros(128, 1);
edge.e1 = zeros(128, 1);
index = 1;
for state = 0:63
    d1 = bitand(state, 1);
    d2 = bitand(bitshift(state, -1), 1);
    d4 = bitand(bitshift(state, -3), 1);
    d5 = bitand(bitshift(state, -4), 1);
    d6 = bitand(bitshift(state, -5), 1);
    for input = 0:1
        nextState = bitshift(input, 5) + bitshift(state, -1);
        edge.from(index) = state + 1;
        edge.to(index) = nextState + 1;
        edge.e0(index) = mod(input + d1 + d2 + d4 + d5, 2);
        edge.e1(index) = mod(input + d1 + d4 + d5 + d6, 2);
        index = index + 1;
    end
end
end

function [seed, info] = local_recover_rapidrider_scrambler_seed(hardCodedBits)
hardCodedBits = int8(hardCodedBits(:) ~= 0);
if numel(hardCodedBits) < 32
    error('RapidRider:ShortCodedStream', 'At least 32 coded bits are required for seed recovery.');
end

persistent serviceCodebook
if isempty(serviceCodebook)
    serviceCodebook = zeros(127, 32, 'int8');
    for candidate = 1:127
        init = int8(dec2bin(candidate, 7).' - '0');
        scrambledService = int8(wlanScramble(zeros(16, 1), double(init)));
        serviceCodebook(candidate, :) = local_bcc80211_encode_rate_half(scrambledService).';
    end
end

distances = sum(serviceCodebook ~= hardCodedBits(1:32).', 2);
[bestDistance, seed] = min(distances);
sortedDistances = sort(distances);

info.bestDistance = double(bestDistance);
info.secondBestDistance = double(sortedDistances(2));
info.margin = double(sortedDistances(2) - sortedDistances(1));
info.tiedBest = sum(distances == bestDistance);
end

function [referenceCoded, referenceScrambled, info] = local_build_rapidrider_reference(referencePayloadHex, scramblerSeed)
payloadHex = regexprep(char(referencePayloadHex), '\s+', '');
if numel(payloadHex) ~= 444
    error('RapidRider:ReferenceLength', 'The reference must contain 444 hex characters (222 bytes).');
end

bytes = uint8(hex2dec(reshape(payloadHex, 2, []).'));
payloadBits = zeros(8 * numel(bytes), 1, 'int8');
for byteIndex = 1:numel(bytes)
    for bitIndex = 1:8
        payloadBits((byteIndex-1)*8 + bitIndex) = int8(bitget(bytes(byteIndex), bitIndex));
    end
end

numPseudoInputs = 1820;
actualPrefixInputs = 224;
rawPseudo = [zeros(16, 1, 'int8'); payloadBits; zeros(6, 1, 'int8')];
rawPseudo(end+1:numPseudoInputs, 1) = 0;

init = int8(dec2bin(double(scramblerSeed), 7).' - '0');
sequenceLength = actualPrefixInputs + numPseudoInputs;
scramblerSequence = int8(wlanScramble(zeros(sequenceLength, 1), double(init)));
alignedSequence = scramblerSequence(actualPrefixInputs + (1:numPseudoInputs));
referenceScrambled = bitxor(rawPseudo, alignedSequence);

tailStart = 16 + numel(payloadBits) + 1;
referenceScrambled(tailStart:tailStart+5) = 0;
referenceCoded = local_bcc80211_encode_rate_half(referenceScrambled);

info.actualPrefixInputs = actualPrefixInputs;
info.codedOffsetDifference = 2 * actualPrefixInputs;
info.r2dTagCodedOffset = 228;
info.sdrTagCodedOffset = 676;
info.r2dTagInputOffset = 114;
info.sdrTagInputOffset = 338;
end

function [tagHat, metricNoFlip, metricFlip] = local_rapidrider_block_decode(referenceCoded, backscatterCoded, tagLength)
numCBPS = 52;
r2dTagOffset = 228;
sdrTagOffset = 676;

referenceCoded = int8(referenceCoded(:) ~= 0);
backscatterCoded = int8(backscatterCoded(:) ~= 0);
tagHat = zeros(tagLength, 1, 'int8');
metricNoFlip = zeros(tagLength, 1);
metricFlip = zeros(tagLength, 1);

for k = 1:tagLength
    refIndex = r2dTagOffset + (k-1)*numCBPS + (1:numCBPS);
    bscIndex = sdrTagOffset + (k-1)*numCBPS + (1:numCBPS);
    refBlock = referenceCoded(refIndex);
    bscBlock = backscatterCoded(bscIndex);
    metricNoFlip(k) = sum(bscBlock ~= refBlock);
    metricFlip(k) = sum(bscBlock ~= (1 - refBlock));
    tagHat(k) = int8(metricFlip(k) < metricNoFlip(k));
end
end

function encoded = local_bcc80211_encode_rate_half(bits)
bits = int8(bits(:) ~= 0);
encoded = zeros(2 * numel(bits), 1, 'int8');
state = uint8(0);
for k = 1:numel(bits)
    input = uint8(bits(k));
    d1 = bitand(state, 1);
    d2 = bitand(bitshift(state, -1), 1);
    d4 = bitand(bitshift(state, -3), 1);
    d5 = bitand(bitshift(state, -4), 1);
    d6 = bitand(bitshift(state, -5), 1);
    encoded(2*k-1) = int8(mod(double(input + d1 + d2 + d4 + d5), 2));
    encoded(2*k)   = int8(mod(double(input + d1 + d4 + d5 + d6), 2));
    state = bitand(uint8(bitshift(input, 5) + bitshift(state, -1)), 63);
end
end


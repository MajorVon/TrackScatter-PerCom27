function [bitsCell, tagDataCell, eqDataSym, varargout] = wlanHTDataRecoverHardPDecoder( ...
    rxHTData, chanEst, noiseVarEst, cfgHT, N_tbps, startSymbolInd, tagData_len, varargin)
%wlanHTDataRecoverHardPDecoder Dual-branch hard-decision Pairwise Decode (PD) BCC decoder.

narginchk(7, 23);
nargoutchk(0, 4);

if nargout>3
    calculateCPE = true;
else
    calculateCPE = false;
end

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
numCBPSSI  = mcsTable.NCBPS/numSS;
numDBPS    = mcsTable.NDBPS;
rate       = mcsTable.Rate;
numOFDMSym = s.NumDataSymbols;
STBC       = numSTS - numSS;
mSTBC      = 1 + (STBC~=0);

coder.internal.errorIf(startSymbolInd >= numOFDMSym, 'wlan:wlanHTDataRecover:InvalidTagStartSymbol');
coder.internal.errorIf(rate ~= 1/2, 'wlan:wlanHTDataRecoverJoint:OnlyRateHalf');

if cfgHT.PSDULength == 0
    bitsCell = {zeros(0, 1, 'int8')};
    tagDataCell = {zeros(0, 1, 'int8')};
    eqDataSym  = zeros(mcsTable.NSD, 0, numSS);
    if calculateCPE==true
        varargout{1} = [];
    end
    return;
end

% Extract TagOnly flag before passing remaining args to the standard parser
tagOnly = false;
filteredVarargin = cell(1, 0);
k = 1;
while k <= numel(varargin)
    if ischar(varargin{k}) && strcmpi(varargin{k}, 'TagOnly') && k+1 <= numel(varargin)
        tagOnly = logical(varargin{k+1});
        k = k + 2;
    else
        filteredVarargin{end+1} = varargin{k}; %#ok<AGROW>
        k = k + 1;
    end
end
recParams = wlan.internal.parseOptionalInputs(mfilename, filteredVarargin{:});

[cfgOFDM,dataInd,pilotInd] = wlan.internal.wlanGetOFDMConfig(cfgHT.ChannelBandwidth, cfgHT.GuardInterval, 'HT', numSTS);

numST = numel([dataInd; pilotInd]);
coder.internal.errorIf(size(chanEst, 1) ~= numST, 'wlan:wlanHTDataRecover:InvalidHTChanEst1D', numST);
coder.internal.errorIf(size(chanEst, 2) ~= numSTS, 'wlan:wlanHTDataRecover:InvalidHTChanEst2D', numSTS);
coder.internal.errorIf(size(chanEst, 3) ~= numRx, 'wlan:wlanHTDataRecover:InvalidHTChanEst3D');

chanEstData = chanEst(dataInd,:,:);
chanEstPilots = chanEst(pilotInd,:,:);

minInputLen = numOFDMSym*(cfgOFDM.FFTLength+cfgOFDM.CyclicPrefixLength);
coder.internal.errorIf(size(rxHTData, 1) < minInputLen, 'wlan:wlanHTDataRecover:ShortHTDataInput', minInputLen);

[ofdmDemodData, ofdmDemodPilots] = wlan.internal.wlanOFDMDemodulate(rxHTData(1:minInputLen, :), cfgOFDM, recParams.OFDMSymbolOffset);

if calculateCPE==true || strcmp(recParams.PilotPhaseTracking, 'PreEQ')
    z = 3;
    refPilots = wlan.internal.htPilots(numOFDMSym, z, cfgHT.ChannelBandwidth, numSTS);
    cpe = wlan.internal.commonPhaseErrorEstimate(ofdmDemodPilots, chanEstPilots, refPilots);
    if strcmp(recParams.PilotPhaseTracking, 'PreEQ')
        ofdmDemodData = wlan.internal.commonPhaseErrorCorrect(ofdmDemodData, cpe);
    end
    if calculateCPE==true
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

if strcmp(cfgHT.ChannelCoding,'BCC')
    deintlvrOut = wlanBCCDeinterleave(qamDemodOut, 'VHT', numCBPSSI, cfgHT.ChannelBandwidth);
else
    error('PairwiseDecode only supports BCC channel coding');
end

streamDeparserOut = wlanStreamDeparse(deintlvrOut, mcsTable.NES, mcsTable.NCBPS, mcsTable.NBPSCS);

softLLR = -streamDeparserOut;
hardBits = (softLLR > 0);

%% Pairwise Viterbi decode
[decodedBitsCell, tagBitsCell] = biHardViterbiDecode(hardBits, rate, N_tbps, startSymbolInd, tagData_len, numCBPSSI, numOFDMSym, tagOnly);

if tagOnly
    bitsCell = {zeros(0, 1, 'int8')};
    tagDataCell = tagBitsCell;
    return;
end

numCandidates = length(decodedBitsCell);
bitsCell = cell(numCandidates, 1);
tagDataCell = cell(numCandidates, 1);

for c = 1:numCandidates
    descramIn = decodedBitsCell{c};
    scramInit = wlan.internal.scramblerInitialState(descramIn(1:7));
    totalBitsNeeded = 16 + 8*cfgHT.PSDULength;
    if length(descramIn) < totalBitsNeeded
        totalBitsNeeded = length(descramIn);
    end
    if all(scramInit==0)
        descramOutData = descramIn(1:totalBitsNeeded);
    else
        descramOutData = wlanScramble(descramIn(1:totalBitsNeeded), scramInit);
    end
    if length(descramOutData) >= 17
        bitsCell{c} = descramOutData(17:end);
    else
        bitsCell{c} = zeros(0, 1, 'int8');
    end
    tagDataCell{c} = tagBitsCell{c};
end

end

%% ------------------------------------------------------------------------
function [decodedBitsCell, tagBitsCell] = biHardViterbiDecode(hardBits, rate, N_tbps, startSymbolInd, tagData_len, numCBPSS, numOFDMSym, tagOnly)

    if nargin < 8
        tagOnly = false;
    end
    if rate ~= 1/2
        error('PairwiseDecode currently only supports rate 1/2 BCC');
    end

    numBCCStates = 64;
    numSteps = length(hardBits) / 2;
    bitsPerBlock = N_tbps * numCBPSS;
    stepsPerBlock = bitsPerBlock / 2;

    tagStartStep = round((startSymbolInd * numCBPSS) / 2) + 1;

    if tagStartStep <= numSteps
        maxTagBits = floor((numSteps - tagStartStep + 1) / stepsPerBlock) + 1;
    else
        maxTagBits = 0;
    end
    actualTagLen = min(tagData_len, maxTagBits);

    %% 1. Precompute BCC edge table (cached across calls)
    [from, to, inVec, e0, e1] = buildBCCEdgeTable();

    %% 2. Block-by-block greedy Viterbi
    INF = int32(200000);
    pathMetric = ones(numBCCStates, 1, 'int32') * INF;
    pathMetric(1) = 0;

    tbState = zeros(numBCCStates, numSteps, 'uint16');
    tbInput = zeros(numBCCStates, numSteps, 'uint8');

    tagBits = zeros(maxTagBits, 1, 'int8');
    tagIdx = 1;

    % Phase A: before tag region (standard Viterbi)
    if tagStartStep > 1
        [pathMetric, tbStateB, tbInputB] = viterbiBlock(from, to, inVec, e0, e1, pathMetric, hardBits, 1, tagStartStep-1, false, INF);
        tbState(:, 1:tagStartStep-1) = tbStateB;
        tbInput(:, 1:tagStartStep-1) = tbInputB;
    end

    % Phase B: tag region (dual-branch)
    currentStep = tagStartStep;
    while currentStep <= numSteps && tagIdx <= maxTagBits
        blockEnd = min(currentStep + stepsPerBlock - 1, numSteps);

        [pmA, tbStateA, tbInputA] = viterbiBlock(from, to, inVec, e0, e1, pathMetric, hardBits, currentStep, blockEnd, false, INF);
        [pmB, tbStateB, tbInputB] = viterbiBlock(from, to, inVec, e0, e1, pathMetric, hardBits, currentStep, blockEnd, true, INF);

        % Compare minimum metric across all states
        mA = min(pmA);
        mB = min(pmB);

        if mB < mA
            pathMetric = pmB;
            tbState(:, currentStep:blockEnd) = tbStateB;
            tbInput(:, currentStep:blockEnd) = tbInputB;
            tagBits(tagIdx) = 1;
        else
            pathMetric = pmA;
            tbState(:, currentStep:blockEnd) = tbStateA;
            tbInput(:, currentStep:blockEnd) = tbInputA;
            tagBits(tagIdx) = 0;
        end

        tagIdx = tagIdx + 1;
        currentStep = blockEnd + 1;
    end

    % Early exit when only tag bits are needed (skip Phase C + traceback)
    if tagOnly
        decodedBitsCell = {zeros(0, 1, 'int8')};
        tagBitsCell = {tagBits(1:actualTagLen)};
        return;
    end

    % Phase C: after tag region (standard Viterbi)
    if currentStep <= numSteps
        [pathMetric, tbStateB, tbInputB] = viterbiBlock(from, to, inVec, e0, e1, pathMetric, hardBits, currentStep, numSteps, false, INF);
        tbState(:, currentStep:numSteps) = tbStateB;
        tbInput(:, currentStep:numSteps) = tbInputB;
    end

    %% 3. Traceback from state 0 (BCC tail biting assumption)
    finalState = 1; % state 0

    decodedBits = zeros(numSteps, 1, 'int8');
    state = finalState;
    for step = numSteps:-1:1
        decodedBits(step) = tbInput(state, step);
        state = tbState(state, step);
    end

    decodedBitsCell = {decodedBits};
    tagBitsCell = {tagBits(1:actualTagLen)};
end

%% ------------------------------------------------------------------------
function [from, to, inVec, e0, e1] = buildBCCEdgeTable()
    persistent FROM TO INV E0 E1
    if isempty(FROM)
        numBCCStates = 64;
        numE = numBCCStates * 2;
        FROM = zeros(numE, 1, 'uint16');
        TO   = zeros(numE, 1, 'uint16');
        INV  = zeros(numE, 1, 'uint8');
        E0   = zeros(numE, 1, 'uint8');
        E1   = zeros(numE, 1, 'uint8');
        k = 1;
        for s = 0:numBCCStates-1
            d1 = bitand(s, 1);
            d2 = bitand(bitshift(s, -1), 1);
            d4 = bitand(bitshift(s, -3), 1);
            d5 = bitand(bitshift(s, -4), 1);
            d6 = bitand(bitshift(s, -5), 1);
            for u = 0:1
                ns = bitshift(u, 5) + bitshift(s, -1);
                FROM(k) = uint16(s + 1);
                TO(k)   = uint16(ns + 1);
                INV(k)  = uint8(u);
                E0(k)   = uint8(mod(u + d1 + d2 + d4 + d5, 2));
                E1(k)   = uint8(mod(u + d1 + d4 + d5 + d6, 2));
                k = k + 1;
            end
        end
    end
    from  = FROM;
    to    = TO;
    inVec = INV;
    e0    = E0;
    e1    = E1;
end

%% ------------------------------------------------------------------------
function [pathMetric, tbState, tbInput] = viterbiBlock(from, to, inVec, e0, e1, initMetric, hardBits, blockStart, blockEnd, flip, INF)
    numBCCStates = 64;
    blockLen = blockEnd - blockStart + 1;
    numE = length(from);

    pathMetric = int32(initMetric);
    tbState = zeros(numBCCStates, blockLen, 'uint16');
    tbInput = zeros(numBCCStates, blockLen, 'uint8');

    for step = 1:blockLen
        rxBit0 = hardBits(2*(blockStart + step - 1) - 1);
        rxBit1 = hardBits(2*(blockStart + step - 1));
        if flip
            rxBit0 = 1 - rxBit0;
            rxBit1 = 1 - rxBit1;
        end

        % Vectorized Hamming branch metric over all 128 edges
        bm = uint8(e0 ~= rxBit0) + uint8(e1 ~= rxBit1);
        candMetric = pathMetric(from) + int32(bm);

        newMetric = ones(numBCCStates, 1, 'int32') * INF;

        % Group-minimum over to-states (small scalar loop, 128 iterations)
        for k = 1:numE
            t = to(k);
            cm = candMetric(k);
            if cm < newMetric(t)
                newMetric(t) = cm;
                tbState(t, step) = from(k);
                tbInput(t, step) = inVec(k);
            end
        end

        pathMetric = newMetric;
    end
end

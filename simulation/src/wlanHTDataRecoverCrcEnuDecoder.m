function [bitsCell, tagDataCell, eqDataSym, varargout] = wlanHTDataRecoverCrcEnuDecoder( ...
    rxHTData, chanEst, noiseVarEst, cfgHT, N_tbps, startSymbolInd, tagData_len, varargin)
%wlanHTDataRecoverCrcEnuDecoder Optimized CRC-enumeration decoder
%
%   Optimizations:
%   1. Vectorized forward Viterbi pass with precomputed edge tables
%   2. int32 integer path metrics (faster than double, sufficient range)
%   3. Integer key deduplication (no sprintf/strcmp in traceback)
%
%   See wlanHTDataRecoverCrcEnuDecoder for original implementation.

%#codegen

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

recParams = wlan.internal.parseOptionalInputs(mfilename, varargin{:});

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
    error('CrcEnu decoder only supports BCC channel coding');
end

streamDeparserOut = wlanStreamDeparse(deintlvrOut, mcsTable.NES, mcsTable.NCBPS, mcsTable.NBPSCS);

softLLR = -streamDeparserOut;
hardBits = (softLLR > 0);

% Optimized CrcEnu decoder with all improvements
[decodedBitsCell, tagBitsCell] = crcEnuViterbiDecode(hardBits, rate, N_tbps, startSymbolInd, tagData_len, numCBPSSI, numOFDMSym);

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
function [decodedBitsCell, tagBitsCell] = crcEnuViterbiDecode(hardBits, rate, N_tbps, startSymbolInd, tagData_len, numCBPSS, numOFDMSym)

    if rate ~= 1/2
        error('CrcEnu decoder currently only supports rate 1/2 BCC');
    end

    numBCCStates = 64;
    numSteps = length(hardBits) / 2;
    numJointStates = numBCCStates * 2; % 128

    %% 1. Precompute BCC trellis (K=7, generators [133 171] octal)
    nextState = zeros(numBCCStates, 2, 'uint8');
    outBits   = zeros(numBCCStates, 2, 2, 'uint8');
    for s = 0:numBCCStates-1
        d1 = bitand(s, 1);
        d2 = bitand(bitshift(s, -1), 1);
        d3 = bitand(bitshift(s, -2), 1);
        d4 = bitand(bitshift(s, -3), 1);
        d5 = bitand(bitshift(s, -4), 1);
        d6 = bitand(bitshift(s, -5), 1);
        for u = 0:1
            nextState(s+1, u+1) = bitshift(u, 5) + bitshift(s, -1);
            outBits(s+1, u+1, 1) = mod(u + d1 + d2 + d4 + d5, 2);
            outBits(s+1, u+1, 2) = mod(u + d1 + d4 + d5 + d6, 2);
        end
    end

    %% 2. Tag region and step types
    tagStartStep = round((startSymbolInd * numCBPSS) / 2) + 1;
    tagPeriodSteps = round((N_tbps * numCBPSS) / 2);

    if tagStartStep <= numSteps
        maxTagBits = floor((numSteps - tagStartStep) / tagPeriodSteps) + 1;
    else
        maxTagBits = 0;
    end
    actualTagLen = min(tagData_len, maxTagBits);
    lastTagBoundaryStep = tagStartStep + actualTagLen * tagPeriodSteps - 1;

    stepType = zeros(numSteps, 1, 'uint8');
    for step = 1:numSteps
        if step >= tagStartStep && step <= lastTagBoundaryStep
            offset = step - tagStartStep;
            if mod(offset, tagPeriodSteps) == 0
                stepType(step) = 2; % boundary
            else
                stepType(step) = 1; % inside, keep tag
            end
        end
    end

    %% 3. Precompute edge tables for 3 step types
    % Type 0: outside tag region (force tag=0). 64 states * 2 inputs = 128 edges
    [from0, to0, in0, e0_0, e1_0] = buildEdgeTable(nextState, outBits, numBCCStates, 0);
    % Type 1: inside tag, non-boundary (keep current tag). 128 states * 2 inputs = 256 edges
    [from1, to1, in1, e0_1, e1_1] = buildEdgeTable(nextState, outBits, numBCCStates, 1);
    % Type 2: boundary (tag can switch). 128 states * 2 inputs * 2 tag choices = 512 edges
    [from2, to2, in2, e0_2, e1_2] = buildEdgeTable(nextState, outBits, numBCCStates, 2);

    numE0 = length(from0);
    numE1 = length(from1);
    numE2 = length(from2);

    %% 4. Forward Viterbi (vectorized branch metric, loop only for group-min)
    INF = int32(200000);
    pathMetric = ones(numJointStates, 1, 'int32') * INF;
    pathMetric(1) = 0;

    tbState = zeros(numJointStates, numSteps, 'uint16');
    tbInput = zeros(numJointStates, numSteps, 'uint8');

    for step = 1:numSteps
        rxBit0 = hardBits(2*step - 1);
        rxBit1 = hardBits(2*step);

        st = stepType(step);
        if st == 0
            from = from0; to = to0; inVec = in0;
            e0 = e0_0; e1 = e1_0; numE = numE0;
        elseif st == 1
            from = from1; to = to1; inVec = in1;
            e0 = e0_1; e1 = e1_1; numE = numE1;
        else
            from = from2; to = to2; inVec = in2;
            e0 = e0_2; e1 = e1_2; numE = numE2;
        end

        % Vectorized Hamming branch metric
        bm = uint8(e0 ~= rxBit0) + uint8(e1 ~= rxBit1);
        candMetric = pathMetric(from) + int32(bm);

        newMetric = ones(numJointStates, 1, 'int32') * INF;

        % Group-minimum over to-states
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

    %% 5. Traceback enforcing BCC tail state = 0
    numCandMax = 2; % at most 2 tail tags * 1 tail state = 2
    candBits   = cell(numCandMax, 1);
    candTags   = cell(numCandMax, 1);
    candMetrics = zeros(numCandMax, 1, 'int32');
    candCount  = 0;

    seenKey0 = int32(-1);
    seenKey1 = int32(-1);

    for finalTag = 0:1
        finalState = finalTag * numBCCStates + 1;
            if pathMetric(finalState) >= INF/2
                continue;
            end

            db = zeros(numSteps, 1, 'int8');
            ts = zeros(numSteps, 1, 'int8');
            state = finalState;
            for step = numSteps:-1:1
                db(step) = tbInput(state, step);
                ts(step) = int8(floor(double(state - 1) / numBCCStates));
                state = tbState(state, step);
            end

            tb = zeros(actualTagLen, 1, 'int8');
            valid = true;
            for k = 1:actualTagLen
                stepIdx = tagStartStep + (k-1) * tagPeriodSteps;
                if stepIdx < 1 || stepIdx > numSteps
                    valid = false;
                    break;
                end
                tb(k) = ts(stepIdx);
            end
            if ~valid
                continue;
            end

            % Integer key dedup (Optimization 3)
            tagKey = int32(0);
            for k = 1:actualTagLen
                tagKey = bitshift(tagKey, 1) + int32(tb(k));
            end

            dupIdx = 0;
            if candCount >= 1 && seenKey0 == tagKey
                dupIdx = 1;
            elseif candCount >= 2 && seenKey1 == tagKey
                dupIdx = 2;
            end

            if dupIdx == 0
                candCount = candCount + 1;
                candBits{candCount} = db;
                candTags{candCount} = tb;
                candMetrics(candCount) = pathMetric(finalState);
                switch candCount
                    case 1, seenKey0 = tagKey;
                    case 2, seenKey1 = tagKey;
                end
            else
                if pathMetric(finalState) < candMetrics(dupIdx)
                    candBits{dupIdx} = db;
                    candMetrics(dupIdx) = pathMetric(finalState);
                end
            end
        end

    %% 6. Sort and output
    if candCount > 0
        decodedBitsCell = cell(candCount, 1);
        tagBitsCell = cell(candCount, 1);
        if candCount > 1
            [~, order] = sort(candMetrics(1:candCount));
            for c = 1:candCount
                decodedBitsCell{c} = candBits{order(c)};
                tagBitsCell{c} = candTags{order(c)};
            end
        else
            decodedBitsCell{1} = candBits{1};
            tagBitsCell{1} = candTags{1};
        end
    else
        decodedBitsCell = {zeros(numSteps, 1, 'int8')};
        tagBitsCell = {zeros(maxTagBits, 1, 'int8')};
    end
end

%% ------------------------------------------------------------------------
function [from, to, inVec, e0, e1] = buildEdgeTable(nextState, outBits, numBCCStates, type)
    if type == 0
        % Outside tag region: force next tag=0. 128 states * 2 inputs = 256 edges
        numE = 256;
        from = zeros(numE, 1, 'uint16');
        to   = zeros(numE, 1, 'uint16');
        inVec = zeros(numE, 1, 'uint8');
        e0   = zeros(numE, 1, 'uint8');
        e1   = zeros(numE, 1, 'uint8');
        e = 1;
        for s = 0:numBCCStates-1
            for tag = 0:1
                joint = s + tag * numBCCStates;
                for u = 0:1
                    from(e) = joint + 1;
                    to(e)   = double(nextState(s+1, u+1)) + 1;  % next tag forced to 0
                    inVec(e) = u;
                    if tag == 0
                        e0(e) = outBits(s+1, u+1, 1);
                        e1(e) = outBits(s+1, u+1, 2);
                    else
                        e0(e) = 1 - outBits(s+1, u+1, 1);
                        e1(e) = 1 - outBits(s+1, u+1, 2);
                    end
                    e = e + 1;
                end
            end
        end
    elseif type == 1
        % Inside tag, non-boundary: keep current tag. 128*2 = 256 edges
        numE = 256;
        from = zeros(numE, 1, 'uint16');
        to   = zeros(numE, 1, 'uint16');
        inVec = zeros(numE, 1, 'uint8');
        e0   = zeros(numE, 1, 'uint8');
        e1   = zeros(numE, 1, 'uint8');
        e = 1;
        for s = 0:numBCCStates-1
            for tag = 0:1
                joint = s + tag * numBCCStates;
                for u = 0:1
                    from(e) = joint + 1;
                    to(e)   = double(nextState(s+1, u+1)) + tag * numBCCStates + 1;
                    inVec(e) = u;
                    if tag == 0
                        e0(e) = outBits(s+1, u+1, 1);
                        e1(e) = outBits(s+1, u+1, 2);
                    else
                        e0(e) = 1 - outBits(s+1, u+1, 1);
                        e1(e) = 1 - outBits(s+1, u+1, 2);
                    end
                    e = e + 1;
                end
            end
        end
    else
        % Boundary: tag can switch. 128*2*2 = 512 edges
        numE = 512;
        from = zeros(numE, 1, 'uint16');
        to   = zeros(numE, 1, 'uint16');
        inVec = zeros(numE, 1, 'uint8');
        e0   = zeros(numE, 1, 'uint8');
        e1   = zeros(numE, 1, 'uint8');
        e = 1;
        for s = 0:numBCCStates-1
            for tag = 0:1
                joint = s + tag * numBCCStates;
                for u = 0:1
                    ns = double(nextState(s+1, u+1));
                    for ct = 0:1
                        from(e) = joint + 1;
                        to(e)   = ns + ct * numBCCStates + 1;
                        inVec(e) = u;
                        if ct == 0
                            e0(e) = outBits(s+1, u+1, 1);
                            e1(e) = outBits(s+1, u+1, 2);
                        else
                            e0(e) = 1 - outBits(s+1, u+1, 1);
                            e1(e) = 1 - outBits(s+1, u+1, 2);
                        end
                        e = e + 1;
                    end
                end
            end
        end
    end
end

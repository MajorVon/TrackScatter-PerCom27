function results = run_fig14(numTrials, snrList, tagLength, outputDir)
%RUN_FIG14 Online Pairwise Decode (PD) vs. Offline DP BER simulation (Fig. 14).
%   Default full run: numTrials = 1000, snrList = 4:2:20, tagLength = 8.

arguments
    numTrials (1,1) double {mustBePositive,mustBeInteger} = 1000
    snrList (1,:) double = 4:2:20
    tagLength (1,1) double {mustBePositive,mustBeInteger} = 8
    outputDir (1,1) string = ""
end

default_startSym  = 13;
default_seed      = 20260828;

expDir = fileparts(mfilename('fullpath'));
srcDir = fullfile(fileparts(expDir), 'src');
if strlength(outputDir) == 0
    outputDir = fullfile(expDir, 'results');
end
if ~isfolder(outputDir)
    mkdir(outputDir);
end

addpath(srcDir);
snrList = double(snrList(:).');
rng(default_seed, 'twister');

cfg = BackscatterSimConfig();
cfg.MCS = 0;
cfg.ChannelCoding = 'BCC';
cfg.PilotPhaseTracking = 'None';
cfg.N_tbps = 1;
cfg.startSymbolInd = default_startSym;
cfg.tagData_len = tagLength;
cfg.numTrials = numTrials;
cfg.receiverMode = 'single';
cfg.decoder = 'StandSoftDecoder';

numSNR = numel(snrList);
onlineErrors = zeros(numTrials, numSNR);
offlineErrors = zeros(numTrials, numSNR);
packetDetectFailures = false(numTrials, numSNR);
codedExtractionFailures = false(numTrials, numSNR);
decodeFailures = false(numTrials, numSNR);

fprintf('=========================================================================\n');
fprintf('  [Fig14 Online PD vs. Offline DP BER Simulation] Trials=%d | SNR=%s dB | TagLen=%d\n', ...
    numTrials, mat2str(snrList), tagLength);
fprintf('=========================================================================\n');

for si = 1:numSNR
    for ti = 1:numTrials
        setup = simPrepare(cfg);
        tagTruth = int8(randi([0, 1], tagLength, 1));
        rx = simTrial(setup, tagTruth, snrList(si));

        if rx.pktDetectFail
            packetDetectFailures(ti, si) = true;
            onlineErrors(ti, si) = tagLength;
            offlineErrors(ti, si) = tagLength;
            continue;
        end

        try
            codedSoft = recoverCodedSoftBits(rx, setup, cfg);
            softLLR = -double(codedSoft(:));
            [onlineBits, offlineBits] = decodeTagSequence( ...
                softLLR, setup.mcsTable.Rate, cfg.N_tbps, ...
                cfg.startSymbolInd, tagLength, setup.mcsTable.NCBPS);
        catch
            codedExtractionFailures(ti, si) = true;
            onlineErrors(ti, si) = tagLength;
            offlineErrors(ti, si) = tagLength;
            continue;
        end

        if numel(onlineBits) ~= tagLength || numel(offlineBits) ~= tagLength
            decodeFailures(ti, si) = true;
            onlineErrors(ti, si) = tagLength;
            offlineErrors(ti, si) = tagLength;
            continue;
        end

        onlineErrors(ti, si) = sum(int8(onlineBits(:)) ~= tagTruth);
        offlineErrors(ti, si) = sum(int8(offlineBits(:)) ~= tagTruth);
    end

    pdBer = mean(onlineErrors(:, si)) / tagLength;
    dpBer = mean(offlineErrors(:, si)) / tagLength;
    pktFail = mean(packetDetectFailures(:, si));
    fprintf('  -> [%2d/%2d] SNR = %2.0f dB: Online PD BER = %8.6f | Offline DP BER = %8.6f (detectFail: %.3f)\n', ...
        si, numSNR, snrList(si), pdBer, dpBer, pktFail);
end

totalTagBits = numTrials * tagLength;
summary = table( ...
    snrList(:), repmat(tagLength, numSNR, 1), ...
    repmat(numTrials, numSNR, 1), repmat(totalTagBits, numSNR, 1), ...
    sum(onlineErrors, 1).', sum(onlineErrors, 1).' / totalTagBits, ...
    sum(offlineErrors, 1).', sum(offlineErrors, 1).' / totalTagBits, ...
    sum(packetDetectFailures, 1).', sum(codedExtractionFailures, 1).', ...
    sum(decodeFailures, 1).', ...
    'VariableNames', {'SNR_dB','tagLength','numPackets','totalTagBits', ...
    'onlinePDErrors','onlinePDBER','offlineDPErrors','offlineDPBER', ...
    'packetDetectFailures','codedExtractionFailures','decodeFailures'});

figureData = summary(:, {'SNR_dB','tagLength','numPackets','totalTagBits', ...
    'onlinePDErrors','onlinePDBER','offlineDPErrors','offlineDPBER'});
figureDataPath = fullfile(outputDir, 'figure14_data.csv');
writetable(figureData, figureDataPath);

results = struct();
results.experiment = 'BER-only comparison of online PD and offline state-wise DP';
results.config = cfg;
results.metricType = 'bounded-soft-hamming';
results.metricDefinition = ['Coded-LLR soft metric with confidence ', ...
    'tanh(abs(LLR)/2) weighting'];
results.numTrials = numTrials;
results.snrList = snrList;
results.tagLength = tagLength;
results.summary = summary;
results.onlineErrors = onlineErrors;
results.offlineErrors = offlineErrors;
results.packetDetectFailures = packetDetectFailures;
results.codedExtractionFailures = codedExtractionFailures;
results.decodeFailures = decodeFailures;
summaryPath = fullfile(outputDir, 'fig14_pd_dp_ber_summary.csv');
trialPath = fullfile(outputDir, 'fig14_pd_dp_ber_trial_results.csv');
matPath = fullfile(outputDir, 'fig14_pd_dp_ber_results.mat');
writetable(summary, summaryPath);
trialTable = buildTrialTable(snrList, tagLength, onlineErrors, ...
    offlineErrors, packetDetectFailures, codedExtractionFailures, ...
    decodeFailures);
writetable(trialTable, trialPath);
save(matPath, 'results', 'summary', 'figureData', 'onlineErrors', ...
    'offlineErrors', 'packetDetectFailures', 'codedExtractionFailures', ...
    'decodeFailures', '-v7.3');

fprintf('-------------------------------------------------------------------------\n');
fprintf('  [Fig14 Done] Saved results to: %s\n', figureDataPath);
fprintf('=========================================================================\n');
end

function codedSoft = recoverCodedSoftBits(rxOne, setup, cfg)
cfgHT = setup.cfgHT;
mcsTable = setup.mcsTable;
numSTS = cfgHT.NumSpaceTimeStreams;
numSS = mcsTable.Nss;
numCBPSSI = mcsTable.NCBPS / numSS;

recParams = wlan.internal.parseOptionalInputs( ...
    'wlanHTDataRecover', 'PilotPhaseTracking', cfg.PilotPhaseTracking);
[cfgOFDM, dataInd, pilotInd] = wlan.internal.wlanGetOFDMConfig( ...
    cfgHT.ChannelBandwidth, cfgHT.GuardInterval, 'HT', numSTS);

numOFDMSym = setup.numSymbols;
minInputLen = numOFDMSym * (cfgOFDM.FFTLength + cfgOFDM.CyclicPrefixLength);
[ofdmDemodData, ofdmDemodPilots] = wlan.internal.wlanOFDMDemodulate( ...
    rxOne.htdata(1:minInputLen, :), cfgOFDM, recParams.OFDMSymbolOffset);

chanEstData = rxOne.chanEstHTLTF(dataInd, :, :);
chanEstPilots = rxOne.chanEstHTLTF(pilotInd, :, :);
if strcmp(recParams.PilotPhaseTracking, 'PreEQ')
    refPilots = wlan.internal.htPilots(numOFDMSym, 3, ...
        cfgHT.ChannelBandwidth, numSTS);
    cpe = wlan.internal.commonPhaseErrorEstimate( ...
        ofdmDemodPilots, chanEstPilots, refPilots);
    ofdmDemodData = wlan.internal.commonPhaseErrorCorrect( ...
        ofdmDemodData, cpe);
end

if numSS < numSTS
    [eqDataSym, csiData] = wlan.internal.wlanSTBCCombine( ...
        ofdmDemodData, chanEstData, numSS, ...
        recParams.EqualizationMethod, rxOne.nVarHT);
else
    [eqDataSym, csiData] = wlan.internal.wlanEqualize( ...
        ofdmDemodData, chanEstData, ...
        recParams.EqualizationMethod, rxOne.nVarHT);
end

qamDemodOut = wlanConstellationDemap(eqDataSym, rxOne.nVarHT, ...
    mcsTable.NBPSCS);
qamDemodOut = bsxfun(@times, ...
    reshape(qamDemodOut, mcsTable.NBPSCS, [], numOFDMSym, numSS), ...
    reshape(csiData, 1, [], 1, numSS));
qamDemodOut = reshape(qamDemodOut, [], numSS);

deintlvrOut = wlanBCCDeinterleave(qamDemodOut, 'VHT', ...
    numCBPSSI, cfgHT.ChannelBandwidth);
codedSoft = wlanStreamDeparse(deintlvrOut, mcsTable.NES, ...
    mcsTable.NCBPS, mcsTable.NBPSCS);
codedSoft = codedSoft(:);
end

function [onlineBits, offlineBits] = decodeTagSequence(codedLLR, rate, ...
        nTbps, startSymbolInd, tagLength, numCBPSS)
if abs(rate - 1/2) > eps
    error('Only rate-1/2 BCC is supported by this Fig. 14 test.');
end

codedLLR = double(codedLLR(:));
numSteps = floor(numel(codedLLR) / 2);
stepsPerBlock = nTbps * numCBPSS / 2;
if stepsPerBlock ~= round(stepsPerBlock)
    error('N_tbps*numCBPSS must be even.');
end
stepsPerBlock = round(stepsPerBlock);
tagStartStep = round(startSymbolInd * numCBPSS / 2) + 1;
if tagStartStep > numSteps
    error('The coded stream does not reach the tag region.');
end
if tagStartStep + tagLength * stepsPerBlock - 1 > numSteps
    error('The coded stream does not contain all requested tag blocks.');
end

edge = cachedEdgeTable();
initialMetric = inf(64, 1);
initialMetric(1) = 0;
stateIndices = (1:64).';
if tagStartStep > 1
    [prefixMetric, ~] = viterbiForwardWithSource(edge, initialMetric, ...
        stateIndices, codedLLR, 1, tagStartStep - 1, false);
else
    prefixMetric = initialMetric;
end

% Online PD commits one bit per block and carries the selected metric vector.
onlineMetric = prefixMetric;
onlineBits = zeros(tagLength, 1, 'int8');
for k = 1:tagLength
    blockStart = tagStartStep + (k - 1) * stepsPerBlock;
    blockEnd = blockStart + stepsPerBlock - 1;
    metric0 = viterbiForwardWithSource(edge, onlineMetric, stateIndices, ...
        codedLLR, blockStart, blockEnd, false);
    metric1 = viterbiForwardWithSource(edge, onlineMetric, stateIndices, ...
        codedLLR, blockStart, blockEnd, true);
    if min(metric1) <= min(metric0)
        onlineBits(k) = 1;
        onlineMetric = metric1;
    else
        onlineMetric = metric0;
    end
end

% Offline DP retains one accumulated metric per BCC state and block parents.
dpMetric = prefixMetric;
parentState = zeros(tagLength, 64, 'uint16');
parentBit = zeros(tagLength, 64, 'int8');
for k = 1:tagLength
    blockStart = tagStartStep + (k - 1) * stepsPerBlock;
    blockEnd = blockStart + stepsPerBlock - 1;
    [metric0, source0] = viterbiForwardWithSource(edge, dpMetric, ...
        stateIndices, codedLLR, blockStart, blockEnd, false);
    [metric1, source1] = viterbiForwardWithSource(edge, dpMetric, ...
        stateIndices, codedLLR, blockStart, blockEnd, true);

    nextMetric = inf(64, 1);
    for state = 1:64
        if metric0(state) <= metric1(state)
            nextMetric(state) = metric0(state);
            parentState(k, state) = uint16(source0(state));
            parentBit(k, state) = int8(0);
        else
            nextMetric(state) = metric1(state);
            parentState(k, state) = uint16(source1(state));
            parentBit(k, state) = int8(1);
        end
    end
    dpMetric = nextMetric;
end

[~, endState] = min(dpMetric);
offlineBits = zeros(tagLength, 1, 'int8');
state = endState;
for k = tagLength:-1:1
    offlineBits(k) = parentBit(k, state);
    state = double(parentState(k, state));
end
end

function [pm, source] = viterbiForwardWithSource(edge, initMetric, ...
        initSource, codedLLR, blockStart, blockEnd, flip)
pm = double(initMetric(:));
source = double(initSource(:));
for step = blockStart:blockEnd
    rx0 = codedLLR(2 * step - 1);
    rx1 = codedLLR(2 * step);
    branchMetric = boundedSoftBranchMetric(edge.e0, edge.e1, ...
        rx0, rx1, flip);

    candidateMetric = pm(edge.from) + branchMetric;
    candidateSource = source(edge.from);
    incomingA = edge.incoming(:, 1);
    incomingB = edge.incoming(:, 2);
    metricA = candidateMetric(incomingA);
    metricB = candidateMetric(incomingB);
    sourceA = candidateSource(incomingA);
    sourceB = candidateSource(incomingB);

    nextMetric = min(metricA, metricB);
    chooseA = metricA <= metricB;
    nextSource = sourceB;
    nextSource(chooseA) = sourceA(chooseA);
    nextSource(~isfinite(nextMetric)) = 0;

    pm = nextMetric;
    source = nextSource;
end
end

function branchMetric = boundedSoftBranchMetric(e0, e1, llr0, llr1, flip)
rxBit0 = llr0 > 0;
rxBit1 = llr1 > 0;
if flip
    rxBit0 = ~rxBit0;
    rxBit1 = ~rxBit1;
end
confidence0 = tanh(abs(llr0) / 2);
confidence1 = tanh(abs(llr1) / 2);
branchMetric = confidence0 .* double(logical(e0) ~= rxBit0) + ...
    confidence1 .* double(logical(e1) ~= rxBit1);
end

function edge = cachedEdgeTable()
persistent edgeCache
if isempty(edgeCache)
    [from, to, e0, e1] = buildBCCEdgeTable();
    incoming = zeros(64, 2);
    for target = 1:64
        idx = find(to == target);
        if numel(idx) ~= 2
            error('BCC trellis target state must have two incoming edges.');
        end
        incoming(target, :) = idx(:).';
    end
    edgeCache = struct('from', from, 'to', to, 'e0', e0, 'e1', e1, ...
        'incoming', incoming);
end
edge = edgeCache;
end

function [from, to, e0, e1] = buildBCCEdgeTable()
from = zeros(128, 1);
to = zeros(128, 1);
e0 = zeros(128, 1);
e1 = zeros(128, 1);
edge = 1;
for state = 0:63
    d1 = bitand(state, 1);
    d2 = bitand(bitshift(state, -1), 1);
    d4 = bitand(bitshift(state, -3), 1);
    d5 = bitand(bitshift(state, -4), 1);
    d6 = bitand(bitshift(state, -5), 1);
    for input = 0:1
        nextState = bitshift(input, 5) + bitshift(state, -1);
        from(edge) = state + 1;
        to(edge) = nextState + 1;
        e0(edge) = mod(input + d1 + d2 + d4 + d5, 2);
        e1(edge) = mod(input + d1 + d4 + d5 + d6, 2);
        edge = edge + 1;
    end
end
end

function tableOut = buildTrialTable(snrList, tagLength, onlineErrors, ...
        offlineErrors, packetFailures, extractionFailures, decodeFailures)
[numTrials, numSNR] = size(onlineErrors);
rows = cell(numTrials * numSNR, 1);
row = 0;
for ti = 1:numTrials
    for si = 1:numSNR
        row = row + 1;
        rows{row} = {ti, snrList(si), tagLength, onlineErrors(ti, si), ...
            offlineErrors(ti, si), packetFailures(ti, si), ...
            extractionFailures(ti, si), decodeFailures(ti, si)};
    end
end
tableOut = cell2table(vertcat(rows{:}), 'VariableNames', { ...
    'trialIndex','SNR_dB','tagLength','onlinePDErrors', ...
    'offlineDPErrors','packetDetectFailure', ...
    'codedExtractionFailure','decodeFailure'});
end

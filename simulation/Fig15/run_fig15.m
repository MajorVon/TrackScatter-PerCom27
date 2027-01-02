function result = run_fig15(tagLengths, numTrials, repetitions, snrDb, outputDir)
%RUN_FIG15 Online Pairwise Decode vs. Offline DP latency sweep (Fig. 15).
%   Default full run: tagLengths = [4, 8, 16, 32, 64], numTrials = 20, repetitions = 10.

arguments
    tagLengths (1,:) double {mustBePositive,mustBeInteger} = [4, 8, 16, 32, 64]
    numTrials (1,1) double {mustBePositive,mustBeInteger} = 20
    repetitions (1,1) double {mustBePositive,mustBeInteger} = 10
    snrDb (1,1) double = 30
    outputDir (1,1) string = ""
end

default_startSym    = 13;
default_seed        = 20260828;

scriptDir = fileparts(mfilename('fullpath'));
srcDir = fullfile(fileparts(scriptDir), 'src');
if strlength(outputDir) == 0
    outputDir = fullfile(scriptDir, 'results');
end
if ~isfolder(outputDir)
    mkdir(outputDir);
end

tagLengths = double(tagLengths(:).');
if any(diff(tagLengths) <= 0)
    error('run_fig15:TagOrder', 'tagLengths must be strictly increasing.');
end

addpath(srcDir);
rng(default_seed, 'twister');

cfg = BackscatterSimConfig();
cfg.MCS = 0;
cfg.ChannelCoding = 'BCC';
cfg.PilotPhaseTracking = 'None';
cfg.N_tbps = 1;
cfg.startSymbolInd = default_startSym;
% Add one payload byte so simPrepare exposes all 64 requested tag blocks.
cfg.MSDULength = 223;
cfg.PSDULength = cfg.MSDULength + 28;
cfg.tagData_len = max(tagLengths);
cfg.numTrials = numTrials;
cfg.receiverMode = 'single';
cfg.decoder = 'StandSoftDecoder';

setup = simPrepare(cfg);
if setup.maxTagBits < max(tagLengths)
    error('run_fig15:TagCapacity', ...
        ['The simulated packet supports %d tag bits, but L=%d was ', ...
        'requested.'], setup.maxTagBits, max(tagLengths));
end

numLengths = numel(tagLengths);
numRows = numTrials * repetitions * numLengths;
sampleRows = cell(numRows, 1);
row = 0;
packetDetectFailures = 0;
codedExtractionFailures = 0;
validTrials = 0;
isWarmedUp = false;

fprintf('=========================================================================\n');
fprintf('  [Fig15 Online PD vs. Offline DP Latency Benchmark] Trials=%d | Reps=%d | SNR=%g dB | TagLengths=%s\n', ...
    numTrials, repetitions, snrDb, mat2str(tagLengths));
fprintf('=========================================================================\n');

for trialIndex = 1:numTrials
    tagTruth = int8(randi([0, 1], max(tagLengths), 1));
    rx = simTrial(setup, tagTruth, snrDb);
    if rx.pktDetectFail
        packetDetectFailures = packetDetectFailures + 1;
        fprintf('Trial %d/%d: packet detection failed\n', ...
            trialIndex, numTrials);
        continue;
    end

    try
        codedSoft = recoverCodedSoftBits(rx.bsc, setup, cfg);
        % Positive LLR favors coded bit 1, matching the PD metric code.
        codedLLR = -double(codedSoft(:));
    catch exception
        codedExtractionFailures = codedExtractionFailures + 1;
        fprintf('Trial %d/%d: coded-domain recovery failed: %s\n', ...
            trialIndex, numTrials, exception.message);
        continue;
    end

    if ~isWarmedUp
        timeOnlineDecoder(codedLLR, setup.mcsTable.Rate, cfg.N_tbps, ...
            cfg.startSymbolInd, max(tagLengths), setup.mcsTable.NCBPS);
        timeOfflineDecoder(codedLLR, setup.mcsTable.Rate, cfg.N_tbps, ...
            cfg.startSymbolInd, max(tagLengths), setup.mcsTable.NCBPS);
        isWarmedUp = true;
    end

    validTrials = validTrials + 1;
    for repeatIndex = 1:repetitions
        for lengthIndex = 1:numLengths
            tagLength = tagLengths(lengthIndex);
            online = timeOnlineDecoder(codedLLR, setup.mcsTable.Rate, ...
                cfg.N_tbps, cfg.startSymbolInd, tagLength, ...
                setup.mcsTable.NCBPS);
            offline = timeOfflineDecoder(codedLLR, setup.mcsTable.Rate, ...
                cfg.N_tbps, cfg.startSymbolInd, tagLength, ...
                setup.mcsTable.NCBPS);

            row = row + 1;
            sampleRows{row} = {trialIndex, repeatIndex, tagLength, ...
                1000 * online.firstOutputSec, 1000 * online.totalSec, ...
                1000 * offline.firstOutputSec, 1000 * offline.totalSec};
        end
    end

    if mod(trialIndex, 5) == 0 || trialIndex == numTrials
        fprintf('  [Progress] Completed trial %2d / %2d\n', trialIndex, numTrials);
    end
end

if row == 0
    error('run_fig15:NoValidTrial', ...
        'No valid simulated coded-domain trace was available.');
end
sampleRows = sampleRows(1:row);
sampleTable = cell2table(vertcat(sampleRows{:}), 'VariableNames', { ...
    'trialIndex','repeatIndex','tagLength', ...
    'onlineFirstOutputMs','onlineTotalMs', ...
    'offlineFirstOutputMs','offlineTotalMs'});

summaryRows = cell(numLengths, 1);
for lengthIndex = 1:numLengths
    tagLength = tagLengths(lengthIndex);
    values = sampleTable(sampleTable.tagLength == tagLength, :);
    summaryRows{lengthIndex} = {tagLength, height(values), ...
        mean(values.onlineFirstOutputMs), ...
        median(values.onlineFirstOutputMs), ...
        mean(values.onlineTotalMs), median(values.onlineTotalMs), ...
        mean(values.offlineFirstOutputMs), ...
        median(values.offlineFirstOutputMs), ...
        mean(values.offlineTotalMs), median(values.offlineTotalMs)};
end

summaryTable = cell2table(vertcat(summaryRows{:}), 'VariableNames', { ...
    'tagLength','numSamples', ...
    'onlineFirstOutputMeanMs','onlineFirstOutputMedianMs', ...
    'onlineTotalMeanMs','onlineTotalMedianMs', ...
    'offlineFirstOutputMeanMs','offlineFirstOutputMedianMs', ...
    'offlineTotalMeanMs','offlineTotalMedianMs'});

samplePath = fullfile(outputDir, 'fig15_timing_sweep_samples.csv');
summaryPath = fullfile(outputDir, 'fig15_timing_sweep_summary.csv');
matPath = fullfile(outputDir, 'fig15_timing_sweep_results.mat');
writetable(sampleTable, samplePath);
writetable(summaryTable, summaryPath);

result = struct();
result.experiment = ['Simulated decoder-side timing comparison of Online PD ', ...
    'and Offline DP'];
result.config = cfg;
result.setupMaxTagBits = setup.maxTagBits;
result.snrDb = snrDb;
result.tagLengths = tagLengths;
result.numTrials = numTrials;
result.repetitions = repetitions;
result.validTrials = validTrials;
result.packetDetectFailures = packetDetectFailures;
result.codedExtractionFailures = codedExtractionFailures;
result.metricType = 'bounded-soft-hamming';
result.metricDefinition = ['Coded-LLR soft metric weighted by ', ...
    'tanh(abs(LLR)/2)'];
result.timeDefinition = ['Decoder processing time from the start of ', ...
    'coded-domain decoding; PHY recovery and RF arrival are excluded.'];
result.sampleTable = sampleTable;
result.summaryTable = summaryTable;
save(matPath, 'result', '-v7.3');

fprintf('-------------------------------------------------------------------------\n');
fprintf('  [Fig15 Summary] (unit: ms)\n');
for li = 1:numLengths
    L = tagLengths(li);
    vals = sampleTable(sampleTable.tagLength == L, :);
    fprintf('  TagLen = %2d: PD_first=%6.3f ms, PD_total=%6.3f ms | DP_first=%6.3f ms, DP_total=%6.3f ms\n', ...
        L, mean(vals.onlineFirstOutputMs), mean(vals.onlineTotalMs), ...
        mean(vals.offlineFirstOutputMs), mean(vals.offlineTotalMs));
end
fprintf('-------------------------------------------------------------------------\n');
fprintf('  [Fig15 Done] Saved results to: %s\n', summaryPath);
fprintf('=========================================================================\n');
end

function timed = timeOnlineDecoder(codedLLR, rate, nTbps, startSymbolInd, ...
        tagLength, numCBPSS)
validateTimingInputs(codedLLR, rate, nTbps, startSymbolInd, tagLength, ...
    numCBPSS);
edge = cachedEdgeTable();
initialMetric = inf(64, 1);
initialMetric(1) = 0;
tagStartStep = round(startSymbolInd * numCBPSS / 2) + 1;
stepsPerBlock = round(nTbps * numCBPSS / 2);

timer = tic;
if tagStartStep > 1
    currentMetric = onlineForwardMetric(edge, initialMetric, codedLLR, ...
        1, tagStartStep - 1, false);
else
    currentMetric = initialMetric;
end

firstOutputSec = NaN;
for blockIndex = 1:tagLength
    blockStart = tagStartStep + (blockIndex - 1) * stepsPerBlock;
    blockEnd = blockStart + stepsPerBlock - 1;
    metric0 = onlineForwardMetric(edge, currentMetric, codedLLR, ...
        blockStart, blockEnd, false);
    metric1 = onlineForwardMetric(edge, currentMetric, codedLLR, ...
        blockStart, blockEnd, true);
    if min(metric1) <= min(metric0)
        currentMetric = metric1;
    else
        currentMetric = metric0;
    end
    if blockIndex == 1
        firstOutputSec = toc(timer);
    end
end
totalSec = toc(timer);
timed = struct('firstOutputSec', firstOutputSec, 'totalSec', totalSec);
end

function pm = onlineForwardMetric(edge, initMetric, codedLLR, ...
        blockStart, blockEnd, flip)
%ONLINEFORWARDMETRIC Online PD's metric-only block update.
% No source, parent, or path traceback is maintained by Online PD.
pm = double(initMetric(:));
for step = blockStart:blockEnd
    rx0 = codedLLR(2 * step - 1);
    rx1 = codedLLR(2 * step);
    branchMetric = onlineSoftBranchMetric(edge.e0, edge.e1, ...
        rx0, rx1, flip);
    candidateMetric = pm(edge.from) + branchMetric;
    pm = min([candidateMetric(edge.incoming(:, 1)), ...
        candidateMetric(edge.incoming(:, 2))], [], 2);
end
end

function branchMetric = onlineSoftBranchMetric(e0, e1, llr0, llr1, flip)
%ONLINE SOFT BRANCH METRIC Shared metric definition, Online PD path.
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

function timed = timeOfflineDecoder(codedLLR, rate, nTbps, startSymbolInd, ...
        tagLength, numCBPSS)
validateTimingInputs(codedLLR, rate, nTbps, startSymbolInd, tagLength, ...
    numCBPSS);
edge = cachedEdgeTable();
stateIndices = (1:64).';
initialMetric = inf(64, 1);
initialMetric(1) = 0;
tagStartStep = round(startSymbolInd * numCBPSS / 2) + 1;
stepsPerBlock = round(nTbps * numCBPSS / 2);

timer = tic;
if tagStartStep > 1
    [dpMetric, ~] = offlineForwardWithSource(edge, initialMetric, ...
        stateIndices, codedLLR, 1, tagStartStep - 1, false);
else
    dpMetric = initialMetric;
end

parentState = zeros(tagLength, 64, 'uint16');
parentBit = zeros(tagLength, 64, 'int8');
for blockIndex = 1:tagLength
    blockStart = tagStartStep + (blockIndex - 1) * stepsPerBlock;
    blockEnd = blockStart + stepsPerBlock - 1;
    [metric0, source0] = offlineForwardWithSource(edge, dpMetric, ...
        stateIndices, codedLLR, blockStart, blockEnd, false);
    [metric1, source1] = offlineForwardWithSource(edge, dpMetric, ...
        stateIndices, codedLLR, blockStart, blockEnd, true);

    nextMetric = inf(64, 1);
    for state = 1:64
        if metric0(state) <= metric1(state)
            nextMetric(state) = metric0(state);
            parentState(blockIndex, state) = uint16(source0(state));
            parentBit(blockIndex, state) = int8(0);
        else
            nextMetric(state) = metric1(state);
            parentState(blockIndex, state) = uint16(source1(state));
            parentBit(blockIndex, state) = int8(1);
        end
    end
    dpMetric = nextMetric;
end

[~, state] = min(dpMetric);
for blockIndex = tagLength:-1:1
    state = double(parentState(blockIndex, state));
end
totalSec = toc(timer);
timed = struct('firstOutputSec', totalSec, 'totalSec', totalSec);
end

function validateTimingInputs(codedLLR, rate, nTbps, startSymbolInd, ...
        tagLength, numCBPSS)
if abs(rate - 1/2) > eps || nTbps * numCBPSS / 2 ~= ...
        round(nTbps * numCBPSS / 2)
    error('run_fig15:UnsupportedConfig', ...
        'The timing test expects rate-1/2 BCC with integral block steps.');
end
numSteps = floor(numel(codedLLR) / 2);
tagStartStep = round(startSymbolInd * numCBPSS / 2) + 1;
stepsPerBlock = round(nTbps * numCBPSS / 2);
if tagStartStep + tagLength * stepsPerBlock - 1 > numSteps
    error('run_fig15:InsufficientCodedInput', ...
        'The coded input does not contain the requested tag sequence.');
end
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

function [pm, source] = offlineForwardWithSource(edge, initMetric, ...
        initSource, codedLLR, blockStart, blockEnd, flip)
%OFFLINEFORWARDWITHSOURCE Offline DP's state-and-parent update.
pm = double(initMetric(:));
source = double(initSource(:));
for step = blockStart:blockEnd
    rx0 = codedLLR(2 * step - 1);
    rx1 = codedLLR(2 * step);
    branchMetric = offlineSoftBranchMetric(edge.e0, edge.e1, ...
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

function branchMetric = offlineSoftBranchMetric(e0, e1, llr0, llr1, flip)
%OFFLINE SOFT BRANCH METRIC Shared metric definition, Offline DP path.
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

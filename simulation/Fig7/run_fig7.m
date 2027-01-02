function results = run_fig7(varargin)
% =========================================================================
% Default configuration (override via Name-Value arguments)
% =========================================================================
default_numTrials    = 1000;
default_tagLen       = 10;
default_startSymInd  = 8;
default_N_tbps       = 1;
default_SNR          = Inf;
default_extraSymbols = 2;
default_scrambler    = 93;
default_seed         = 20260610;
% =========================================================================

scriptDir = fileparts(mfilename('fullpath'));
defaultOutputDir = fullfile(scriptDir, 'results');

p = inputParser;
addParameter(p, 'numTrials', default_numTrials);
addParameter(p, 'tagLen', default_tagLen);
addParameter(p, 'startSymbolInd', default_startSymInd);
addParameter(p, 'N_tbps', default_N_tbps);
addParameter(p, 'SNR', default_SNR);
addParameter(p, 'PSDULength', []);
addParameter(p, 'extraSymbols', default_extraSymbols);
addParameter(p, 'scramblerInitialization', default_scrambler);
addParameter(p, 'seed', default_seed);
addParameter(p, 'outputDir', defaultOutputDir);
parse(p, varargin{:});
opts = p.Results;

if opts.N_tbps ~= 1
    error('run_fig7:Ntbps', ...
        'This Fig. 7 experiment uses one OFDM symbol per tag bit.');
end
if opts.tagLen < 1 || opts.startSymbolInd < 0
    error('run_fig7:coverage', ...
        'tagLen must be positive and startSymbolInd must be nonnegative.');
end

srcDir = fullfile(fileparts(scriptDir), 'src');
addpath(srcDir);

outDir = char(opts.outputDir);
if ~exist(outDir, 'dir')
    mkdir(outDir);
end

rng(opts.seed, 'twister');
fprintf('=========================================================================\n');
fprintf('  [Fig7 Coding-Domain Similarity Across Modulation & Code Rates] Trials=%d | TagLen=%d\n', ...
    opts.numTrials, opts.tagLen);
fprintf('=========================================================================\n');

% Header MCS values select the standard preamble/signaling fields. The
% custom HT-DATA builder uses the modulation/rate pair specified below.
modulation = struct( ...
    'label', {'BPSK', 'QPSK', '16-QAM', '64-QAM'}, ...
    'headerMcs', {0, 1, 3, 5}, ...
    'nbpsc', {1, 2, 4, 6}, ...
    'ncbps', {52, 104, 208, 312}, ...
    'rate', {1/2, 1/2, 1/2, 1/2}, ...
    'rateLabel', {'1/2', '1/2', '1/2', '1/2'});

puncturing = struct( ...
    'label', {'1/2', '2/3', '3/4', '5/6'}, ...
    'headerMcs', {5, 5, 6, 7}, ...
    'nbpsc', {6, 6, 6, 6}, ...
    'ncbps', {312, 312, 312, 312}, ...
    'rate', {1/2, 2/3, 3/4, 5/6}, ...
    'rateLabel', {'1/2', '2/3', '3/4', '5/6'});

modulationResults = repmat(emptyResult(), 1, numel(modulation));
for i = 1:numel(modulation)
    modulationResults(i) = runCondition(modulation(i), opts);
end

puncturingResults = repmat(emptyResult(), 1, numel(puncturing));
for i = 1:numel(puncturing)
    puncturingResults(i) = runCondition(puncturing(i), opts);
end

results = struct();
optsToSave = opts;
if strcmp(char(java.io.File(outDir).getCanonicalPath()), ...
          char(java.io.File(defaultOutputDir).getCanonicalPath()))
    optsToSave.outputDir = 'results';
end
results.options = optsToSave;
results.modulation = modulationResults;
results.puncturing = puncturingResults;
save(fullfile(outDir, 'figure7_similarity_results.mat'), 'results', '-v7');
writeCsv(fullfile(outDir, 'figure7a_modulation_similarity.csv'), modulationResults);
writeCsv(fullfile(outDir, 'figure7b_puncturing_similarity.csv'), puncturingResults);
fprintf('Figure 7 full-PHY result data written to %s\n', outDir);
end

function r = emptyResult()
r = struct('label', '', 'rateLabel', '', 'headerMcs', 0, ...
    'nbpsc', 0, 'ncbps', 0, 'rate', 0, 'mask', [], 'maskWeight', 0, ...
    'ndbps', 0, 'PSDULength', 0, 'numSymbols', 0, 'validTrials', 0, ...
    'packetDetectFailures', 0, 'decodeFailures', 0, ...
    'packetSimilarity', [], 'worstSymbolSimilarity', [], ...
    'packetSummary', [], 'symbolSummary', []);
end

function r = runCondition(cond, opts)
setup = buildSetup(cond, opts);

mask = deriveMask(cond.nbpsc, cond.ncbps);
activeStart = opts.startSymbolInd * cond.ncbps + 1;
activeLength = opts.tagLen * cond.ncbps;
activeEnd = activeStart + activeLength - 1;
if activeEnd > setup.numSymbols * cond.ncbps
    error('run_fig7:coverage', ...
        'The tag region exceeds the generated HT-DATA field.');
end
activeIdx = activeStart:activeEnd;

packetSimilarity = nan(opts.numTrials, 1);
worstSymbolSimilarity = nan(opts.numTrials, 1);
detectFailures = 0;
decodeFailures = 0;

fprintf('  %-8s rate=%-4s PSDU=%d bytes symbols=%d\n', ...
    cond.label, cond.rateLabel, setup.PSDULength, setup.numSymbols);

for trial = 1:opts.numTrials
    tagBits = int8(randi([0, 1], opts.tagLen, 1));
    rx = runTrial(setup, tagBits, opts.SNR);
    if rx.pktDetectFail
        detectFailures = detectFailures + 1;
        continue;
    end

    try
        rawBits = forwardBits(rx, setup, cond);
        decodedPsdu = recoverPsdu(rx, setup, cond);
        recodedBits = reencodePsdu(decodedPsdu, setup, cond);
    catch ME
        decodeFailures = decodeFailures + 1;
        if decodeFailures == 1
            fprintf('    first decode failure: %s\n', ME.message);
        end
        continue;
    end

    if numel(rawBits) < activeEnd || numel(recodedBits) < activeEnd
        decodeFailures = decodeFailures + 1;
        continue;
    end

    mismatch = xor(logical(rawBits(activeIdx)), ...
        logical(recodedBits(activeIdx)));
    packetSimilarity(trial) = 100 * (1 - nnz(mismatch) / activeLength);

    perSymbol = zeros(opts.tagLen, 1);
    for k = 1:opts.tagLen
        idx = opts.startSymbolInd * cond.ncbps + ...
            (k - 1) * cond.ncbps + (1:cond.ncbps);
        perSymbol(k) = 100 * (1 - nnz(xor( ...
            logical(rawBits(idx)), logical(recodedBits(idx)))) / cond.ncbps);
    end
    worstSymbolSimilarity(trial) = min(perSymbol);
end

packetSimilarity = packetSimilarity(isfinite(packetSimilarity));
worstSymbolSimilarity = worstSymbolSimilarity(isfinite(worstSymbolSimilarity));
if isempty(packetSimilarity)
    error('run_fig7:noValidTrials', ...
        'No valid full-PHY trials were obtained for %s.', cond.label);
end

r = emptyResult();
r.label = cond.label;
r.rateLabel = cond.rateLabel;
r.headerMcs = cond.headerMcs;
r.nbpsc = cond.nbpsc;
r.ncbps = cond.ncbps;
r.rate = cond.rate;
r.mask = mask;
r.maskWeight = nnz(mask);
r.ndbps = setup.ndbps;
r.PSDULength = setup.PSDULength;
r.numSymbols = setup.numSymbols;
r.validTrials = numel(packetSimilarity);
r.packetDetectFailures = detectFailures;
r.decodeFailures = decodeFailures;
r.packetSimilarity = packetSimilarity;
r.worstSymbolSimilarity = worstSymbolSimilarity;
r.packetSummary = summarize(packetSimilarity);
r.symbolSummary = summarize(worstSymbolSimilarity);

fprintf('    valid=%d detectFail=%d decodeFail=%d packet=%.2f%% worst-symbol=%.2f%%\n', ...
    r.validTrials, detectFailures, decodeFailures, ...
    r.packetSummary.median, r.symbolSummary.median);
end

function setup = buildSetup(cond, opts)
cfgHT = wlanHTConfig;
cfgHT.ChannelBandwidth = 'CBW20';
cfgHT.NumTransmitAntennas = 1;
cfgHT.NumSpaceTimeStreams = 1;
cfgHT.MCS = cond.headerMcs;
cfgHT.ChannelCoding = 'BCC';

needSymbols = opts.startSymbolInd + opts.tagLen + opts.extraSymbols;
if isempty(opts.PSDULength)
    psduLength = ceil((needSymbols * cond.ncbps * cond.rate - 22) / 8);
    psduLength = max(psduLength, 29);
else
    psduLength = opts.PSDULength;
end
cfgHT.PSDULength = psduLength;

ind = wlanFieldIndices(cfgHT);
fs = wlanSampleRate(cfgHT);
[cfgOFDM, ~, ~] = wlan.internal.wlanGetOFDMConfig( ...
    cfgHT.ChannelBandwidth, cfgHT.GuardInterval, 'HT', 1);
Ns = cfgOFDM.FFTLength + cfgOFDM.CyclicPrefixLength;

msduLength = max(1, psduLength - 28);
txMSDU = randi([0, 255], msduLength, 1);
txFrameCfg = wlanMACFrameConfig('FrameType', 'Data', ...
    'FrameFormat', 'HT-Mixed');
mpdu = wlanMACFrame(txMSDU, txFrameCfg, 'OutputFormat', 'bits');
if numel(mpdu) ~= 8 * psduLength
    error('run_fig7:mpduLength', ...
        'Generated MPDU length does not match PSDULength.');
end

% Generate the complete HT preamble and signaling fields.  The data field
% is replaced by the requested modulation/rate implementation below.
txStandard = wlanWaveformGenerator(mpdu, cfgHT, ...
    'ScramblerInitialization', opts.scramblerInitialization, ...
    'WindowTransitionTime', 0);
htDataStart = ind.HTData(1);
txPreamble = txStandard(1:htDataStart-1, :);
txData = customHTData(mpdu, cfgHT, cond, opts.scramblerInitialization);
txWaveform = [txPreamble; txData];

numSymbols = size(txData, 1) / Ns;
if abs(numSymbols - round(numSymbols)) > eps
    error('run_fig7:dataLength', ...
        'Custom HT-DATA length is not an integer number of OFDM symbols.');
end
numSymbols = round(numSymbols);

setup = struct();
setup.cfgHT = cfgHT;
setup.ind = ind;
setup.fs = fs;
setup.Ns = Ns;
setup.txWaveform = txWaveform;
setup.htDataStart = htDataStart;
setup.htDataLength = size(txData, 1);
setup.numSymbols = numSymbols;
setup.startSymbolInd = opts.startSymbolInd;
setup.ndbps = round(cond.ncbps * cond.rate);
setup.PSDULength = psduLength;
setup.scramblerInitialization = opts.scramblerInitialization;
setup.signalPower = mean(abs(txWaveform).^2);
end

function tf = isStandardCondition(cfgHT, cond)
table = wlan.internal.getRateTable(cfgHT);
tf = table.NBPSCS == cond.nbpsc && abs(table.Rate - cond.rate) < eps;
end

function y = customHTData(psdu, cfgHT, cond, scramblerInitialization)
% Build an HT-DATA field using the requested modulation and BCC rate.
ncbps = cond.ncbps;
ndbps = round(ncbps * cond.rate);
numSymbols = ceil((16 + numel(psdu) + 6) / ndbps);
numPad = numSymbols * ndbps - (16 + numel(psdu) + 6);

scramInitBits = int8(dec2bin(scramblerInitialization, 7).' - '0');
raw = [zeros(16, 1, 'int8'); int8(psdu(:)); ...
    zeros(6, 1, 'int8'); zeros(numPad, 1, 'int8')];
scrambled = int8(wlanScramble(double(raw), scramInitBits) ~= 0);
scrambled(16 + numel(psdu) + (1:6)) = 0;

encoded = wlanBCCEncode(scrambled, cond.rate);
encoded = encoded(:);
if numel(encoded) ~= numSymbols * ncbps
    error('run_fig7:encodedLength', ...
        'BCC output length %d does not match %d.', ...
        numel(encoded), numSymbols * ncbps);
end

streamParsed = wlanStreamParse(encoded, 1, ncbps, cond.nbpsc);
interleaved = wlanBCCInterleave(streamParsed, 'VHT', ncbps, ...
    cfgHT.ChannelBandwidth);
mapped = wlanConstellationMap(interleaved, cond.nbpsc);
mapped = reshape(mapped, ncbps / cond.nbpsc, numSymbols, 1);

ofdm = wlan.internal.vhtOFDMInfo('HT-Data', ...
    cfgHT.ChannelBandwidth, 1, cfgHT.GuardInterval);
pilots = wlan.internal.htPilots(numSymbols, 3, ...
    cfgHT.ChannelBandwidth, 1);
packedData = complex(zeros(ofdm.FFTLength, numSymbols, 1));
packedData(ofdm.ActiveFFTIndices(ofdm.DataIndices), :, :) = mapped;
packedData(ofdm.ActiveFFTIndices(ofdm.PilotIndices), :, :) = pilots;

gamma = wlan.internal.vhtCarrierRotations(ofdm.NumSubchannels);
rotatedData = packedData .* gamma;
chanBWInMHz = ofdm.NumSubchannels * 20;
csh = wlan.internal.getCyclicShiftVal('VHT', 1, chanBWInMHz);
dataCycShift = wlan.internal.cyclicShift(rotatedData, csh, ...
    ofdm.FFTLength);
dataSpMapped = wlan.internal.spatialMap(dataCycShift, ...
    cfgHT.SpatialMapping, cfgHT.NumTransmitAntennas, ...
    cfgHT.SpatialMappingMatrix);

y = wlan.internal.wlanOFDMModulate(dataSpMapped, ofdm.CPLength);
y = y * ofdm.FFTLength / sqrt(ofdm.NumTones);
end

function rx = runTrial(setup, tagData, snr)
tx = setup.txWaveform;
ptr = double(setup.htDataStart) + ...
    double(setup.Ns) * double(setup.startSymbolInd);
samplesPerSymbol = double(setup.Ns);
for k = 1:numel(tagData)
    if tagData(k) == 1
        idx = ptr + samplesPerSymbol * (k - 1) + ...
            (0:samplesPerSymbol - 1);
        if idx(end) > size(tx, 1)
            break;
        end
        tx(idx) = -tx(idx);
    end
end
if isinf(snr)
    rxWaveform = tx;
else
    noisePower = setup.signalPower / 10^(snr / 10);
    rxWaveform = tx + sqrt(noisePower / 2) * ...
        (randn(size(tx)) + 1j * randn(size(tx)));
end
rx = processReceiver(rxWaveform, setup);
end

function out = processReceiver(rxWaveform, setup)
cfgHT = setup.cfgHT;
ind = setup.ind;
pktOffset = wlanPacketDetect(rxWaveform, cfgHT.ChannelBandwidth);
if isempty(pktOffset) || pktOffset < 0 || ...
        pktOffset + setup.htDataStart - 1 + setup.htDataLength > size(rxWaveform, 1)
    out = emptyReceiver(cfgHT);
    return;
end

lstf = rxWaveform(pktOffset + (ind.LSTF(1):ind.LSTF(2)), :);
coarseFreqOffset = wlanCoarseCFOEstimate(lstf, cfgHT.ChannelBandwidth);
rxWaveform = helperFrequencyOffset(rxWaveform, setup.fs, -coarseFreqOffset);

nonHT = rxWaveform(pktOffset + (ind.LSTF(1):ind.LSIG(2)), :);
finePktOffset = wlanSymbolTimingEstimate(nonHT, cfgHT.ChannelBandwidth);
pktOffset = pktOffset + finePktOffset;
if pktOffset < 0 || pktOffset + setup.htDataStart - 1 + ...
        setup.htDataLength > size(rxWaveform, 1)
    out = emptyReceiver(cfgHT);
    return;
end

lltf = rxWaveform(pktOffset + (ind.LLTF(1):ind.LLTF(2)), :);
fineFreqOffset = wlanFineCFOEstimate(lltf, cfgHT.ChannelBandwidth);
rxWaveform = helperFrequencyOffset(rxWaveform, setup.fs, -fineFreqOffset);

htltf = rxWaveform(pktOffset + (ind.HTLTF(1):ind.HTLTF(2)), :);
htltfDemod = wlanHTLTFDemodulate(htltf, cfgHT);
chanEstHTLTF = wlanHTLTFChannelEstimate(htltfDemod, cfgHT);

htdata = rxWaveform(pktOffset + (setup.htDataStart: ...
    setup.htDataStart + setup.htDataLength - 1), :);
nVarHT = htNoiseEstimate(htdata, chanEstHTLTF, cfgHT);

out = struct('pktDetectFail', false, 'htdata', htdata, ...
    'chanEstHTLTF', chanEstHTLTF, 'nVarHT', max(nVarHT, eps), ...
    'cfgHT', cfgHT);
end

function out = emptyReceiver(cfgHT)
out = struct('pktDetectFail', true, 'htdata', [], ...
    'chanEstHTLTF', [], 'nVarHT', [], 'cfgHT', cfgHT);
end

function bits = forwardBits(rx, setup, cond)
[cfgOFDM, dataInd, ~] = wlan.internal.wlanGetOFDMConfig( ...
    setup.cfgHT.ChannelBandwidth, setup.cfgHT.GuardInterval, 'HT', 1);
symLen = cfgOFDM.FFTLength + cfgOFDM.CyclicPrefixLength;
numSymbols = floor(size(rx.htdata, 1) / symLen);
[dem, ~] = wlan.internal.wlanOFDMDemodulate( ...
    rx.htdata(1:numSymbols * symLen, :), cfgOFDM, 1);
chanData = rx.chanEstHTLTF(dataInd, :, :);
[eq, ~] = wlan.internal.wlanEqualize(dem, chanData, ...
    'MMSE', rx.nVarHT);

hard = wlanConstellationDemap(eq, rx.nVarHT, cond.nbpsc, 'hard');
hard = reshape(hard, [], 1);
bits = zeros(cond.ncbps * numSymbols, 1, 'int8');
for s = 1:numSymbols
    blk = hard((s - 1) * cond.ncbps + (1:cond.ncbps));
    bits((s - 1) * cond.ncbps + (1:cond.ncbps)) = int8( ...
        wlanBCCDeinterleave(blk, 'VHT', cond.ncbps, ...
        setup.cfgHT.ChannelBandwidth));
end
end

function psduBits = recoverPsdu(rx, setup, cond)
[cfgOFDM, dataInd, ~] = wlan.internal.wlanGetOFDMConfig( ...
    setup.cfgHT.ChannelBandwidth, setup.cfgHT.GuardInterval, 'HT', 1);
symLen = cfgOFDM.FFTLength + cfgOFDM.CyclicPrefixLength;
numSymbols = floor(size(rx.htdata, 1) / symLen);
[dem, ~] = wlan.internal.wlanOFDMDemodulate( ...
    rx.htdata(1:numSymbols * symLen, :), cfgOFDM, 1);
chanData = rx.chanEstHTLTF(dataInd, :, :);
[eq, csi] = wlan.internal.wlanEqualize(dem, chanData, ...
    'MMSE', rx.nVarHT);

soft = wlanConstellationDemap(eq, rx.nVarHT, cond.nbpsc);
soft = bsxfun(@times, reshape(soft, cond.nbpsc, [], ...
    numSymbols, 1), reshape(csi, 1, [], 1, 1));
soft = reshape(soft, cond.nbpsc, [], numSymbols);
soft = reshape(soft, cond.ncbps * numSymbols, 1, 1);
deintlvr = wlanBCCDeinterleave(soft, 'VHT', cond.ncbps, ...
    setup.cfgHT.ChannelBandwidth);
streamDeparser = wlanStreamDeparse(deintlvr, 1, cond.ncbps, cond.nbpsc);
% Use one common soft-decision BCC decoder and traceback depth 100 for every
% modulation/rate condition.
decoded = wlanBCCDecode(streamDeparser, cond.rate, 'soft', 100);
decoded = decoded(:);
dataLen = numSymbols * setup.ndbps;
if numel(decoded) < dataLen
    error('run_fig7:shortDecode', ...
        'BCC decoder returned %d bits; %d required.', numel(decoded), dataLen);
end
decoded = decoded(1:dataLen);

descrambleLen = 16 + 8 * setup.PSDULength;
if descrambleLen > numel(decoded)
    error('run_fig7:shortDescramble', ...
        'Decoded data does not contain the complete PSDU.');
end
scramInit = wlan.internal.scramblerInitialState(decoded(1:7));
if all(scramInit == 0)
    descrambled = decoded(1:descrambleLen);
else
    descrambled = wlanScramble(decoded(1:descrambleLen), scramInit);
end
psduBits = int8(descrambled(17:end) ~= 0);
end

function codeBits = reencodePsdu(psduBits, setup, cond)
numSymbols = setup.numSymbols;
rawLen = numSymbols * setup.ndbps;
numPad = rawLen - (16 + numel(psduBits) + 6);
if numPad < 0
    error('run_fig7:reencodeLength', ...
        'Decoded PSDU is longer than the generated data field.');
end
scramInitBits = int8(dec2bin(setup.scramblerInitialization, 7).' - '0');
raw = [zeros(16, 1, 'int8'); int8(psduBits(:)); ...
    zeros(6, 1, 'int8'); zeros(numPad, 1, 'int8')];
scrambled = int8(wlanScramble(double(raw), scramInitBits) ~= 0);
scrambled(16 + numel(psduBits) + (1:6)) = 0;
codeBits = int8(wlanBCCEncode(scrambled, cond.rate) ~= 0);
codeBits = codeBits(:);
expected = numSymbols * cond.ncbps;
if numel(codeBits) < expected
    error('run_fig7:shortReencode', ...
        'Re-encoded sequence is shorter than the HT-DATA field.');
end
codeBits = codeBits(1:expected);
end

function mask = deriveMask(nbpsc, ncbps)
reference = [];
for trial = 1:20
    c = randi([0 1], ncbps, 1);
    interleaved = wlanBCCInterleave(c, 'VHT', ncbps, 'CBW20');
    symbols = wlanConstellationMap(interleaved, nbpsc);
    rotated = -symbols;
    demapped = wlanConstellationDemap(rotated, 0, nbpsc, 'hard');
    recovered = wlanBCCDeinterleave(demapped, 'VHT', ncbps, 'CBW20');
    candidate = int8(xor(logical(c), logical(recovered)));
    if isempty(reference)
        reference = candidate;
    elseif ~isequal(reference, candidate)
        error('run_fig7:dataDependentMask', ...
            'The phase-rotation mask is not data independent.');
    end
end
mask = reference;
end

function s = summarize(values)
s = struct('p05', prctile(values, 5), 'median', median(values), ...
    'p95', prctile(values, 95), 'min', min(values), 'max', max(values), ...
    'mean', mean(values));
end

function writeCsv(path, values)
fid = fopen(path, 'w');
if fid < 0
    error('run_fig7:csvOpen', ...
        'Cannot open %s.', path);
end
cleanup = onCleanup(@() fclose(fid));
fprintf(fid, ['label,rate,header_mcs,NBPSC,NCBPS,NDBPS,PSDULength,' ...
    'num_symbols,mask_weight,valid_trials,detect_failures,decode_failures,' ...
    'packet_p05,packet_median,packet_p95,' ...
    'symbol_p05,symbol_median,symbol_p95\n']);
for i = 1:numel(values)
    r = values(i);
    fprintf(fid, '%s,%g,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f\n', ...
        r.label, r.rate, r.headerMcs, r.nbpsc, r.ncbps, r.ndbps, ...
        r.PSDULength, r.numSymbols, r.maskWeight, r.validTrials, ...
        r.packetDetectFailures, r.decodeFailures, ...
        r.packetSummary.p05, r.packetSummary.median, r.packetSummary.p95, ...
        r.symbolSummary.p05, r.symbolSummary.median, r.symbolSummary.p95);
end
end

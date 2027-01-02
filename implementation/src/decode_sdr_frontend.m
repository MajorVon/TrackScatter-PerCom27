function result = decode_sdr_frontend(iqFile, cfg, varargin)
%DECODE_SDR_FRONTEND 802.11n SDR IQ packet detection, sync, equalization & tag decoding frontend.
%   Unified real-waveform SDR frontend for Figs. 18, 19, 20, and 21.

p = inputParser;
addParameter(p, 'OutputDirectory', '');
addParameter(p, 'StartSymbolInd', cfg.startSymbolInd);
addParameter(p, 'MaxPackets', inf);
addParameter(p, 'ExpectedMCS', cfg.expectedMCS);
addParameter(p, 'ExpectedPSDULength', cfg.expectedPSDULength);
addParameter(p, 'TagTruth', cfg.tagBitsText);
addParameter(p, 'OFDMSymbolOffset', 0.75);
addParameter(p, 'PilotPhaseTracking', 'ModuloPiLinear');
addParameter(p, 'SaveEvidence', false);
addParameter(p, 'UseMexPacketDetect', true);
addParameter(p, 'SampleRange', []);
parse(p, varargin{:});
opt = p.Results;

thisDir = fileparts(mfilename('fullpath'));
addpath(thisDir, fullfile(thisDir, 'mex'));
warnState = warning('off', 'wlan:wlanFormatDetect:LSIGCheckFailed');
restoreWarn = onCleanup(@() warning(warnState));

truthText = char(string(opt.TagTruth));
tagDataLength = numel(truthText);
if tagDataLength < 1 || any(~ismember(truthText, '01'))
    error('TagTruth must be a non-empty 0/1 character vector.');
end
tagTruth = int8(truthText(:) - '0');

if ~isfile(iqFile)
    error('IQ capture file not found: %s', iqFile);
end
if isempty(opt.OutputDirectory)
    outputDir = fullfile(fileparts(iqFile), '..', 'analysis');
else
    outputDir = char(opt.OutputDirectory);
end
if ~exist(outputDir, 'dir'), mkdir(outputDir); end

if isempty(opt.SampleRange)
    loaded = load(iqFile, 'rxIQ', 'metadata');
    rxIQ = loaded.rxIQ(:);
    metadata = loaded.metadata;
else
    sampleRange = double(opt.SampleRange(:).');
    source = matfile(iqFile);
    iqSize = size(source, 'rxIQ');
    if iqSize(1) == 1
        rxIQ = source.rxIQ(1, sampleRange(1):sampleRange(2)).';
    else
        rxIQ = source.rxIQ(sampleRange(1):sampleRange(2), 1);
    end
    metadata = source.metadata;
    metadata.sampleRange = sampleRange;
    metadata.actualSamples = numel(rxIQ);
    metadata.captureDurationSec = numel(rxIQ) / metadata.captureSampleRate;
end

fs = metadata.captureSampleRate;
iqScale = 1;
if isfield(metadata, 'iqScale') && ~isempty(metadata.iqScale)
    iqScale = double(metadata.iqScale);
end

baseCfg = wlanHTConfig('MCS', opt.ExpectedMCS, ...
    'ChannelBandwidth', cfg.channelBandwidth, ...
    'PSDULength', opt.ExpectedPSDULength, ...
    'NumTransmitAntennas', 1, 'NumSpaceTimeStreams', 1, ...
    'GuardInterval', cfg.guardInterval);
if abs(fs - wlanSampleRate(baseCfg)) > 1
    error('IQ sample rate %.3f MS/s does not match WLAN configuration.', fs / 1e6);
end

ind = doubleIndices(wlanFieldIndices(baseCfg));
baseDataInd = double(wlanFieldIndices(baseCfg, 'HT-DATA'));
Ns = double(ind.LSIG(2) - ind.LSIG(1) + 1);
minPktLen = double(ind.LSIG(2));
frameSamples = round(cfg.frameDurationSec * fs);
overlapSamples = max(minPktLen, round(cfg.overlapDurationSec * fs));
numFrames = ceil(numel(rxIQ) / frameSamples);
prevTail = complex(zeros(0, 1));
lastOffset = -inf;
records = repmat(emptyRecord(), 0, 1);
hardEvidence = cell(0, 1);
softEvidence = cell(0, 1);

stats = struct('detected', 0, 'htmf', 0, 'htsig', 0, 'target', 0, ...
    'complete', 0, 'hardDecoded', 0, 'softDecoded', 0, 'duplicates', 0, ...
    'failures', 0, 'lastError', "");

useMexDetect = opt.UseMexPacketDetect && strcmpi(cfg.channelBandwidth, 'CBW20') && ...
    abs(fs - 20e6) < 1 && exist('packet_detect_first_mex', 'file') == 3;

for frameIdx = 1:numFrames
    first = (frameIdx - 1) * frameSamples + 1;
    last = min(numel(rxIQ), frameIdx * frameSamples);
    chunk = double(rxIQ(first:last)) * iqScale;
    waveform = [prevTail; chunk]; %#ok<AGROW>
    absoluteBase = first - 1 - numel(prevTail);
    searchOffset = 0;
    candidates = 0;

    while searchOffset + minPktLen <= numel(waveform) && ...
            candidates < cfg.maxCandidatesPerFrame && numel(records) < opt.MaxPackets
        if useMexDetect
            rel = packet_detect_first_mex(waveform, searchOffset, cfg.packetDetectThreshold);
            if rel < 0, rel = []; end
        else
            rel = wlanPacketDetect(waveform, cfg.channelBandwidth, ...
                searchOffset, cfg.packetDetectThreshold);
        end
        if isempty(rel), break; end

        pktOffset = double(searchOffset) + double(rel);
        candidates = candidates + 1;
        stats.detected = stats.detected + 1;

        try
            if pktOffset + ind.LSIG(2) > numel(waveform), break; end
            lstf = waveform(pktOffset + (ind.LSTF(1):ind.LSTF(2)));
            coarse = wlanCoarseCFOEstimate(lstf, cfg.channelBandwidth);
            nonHT = helperFrequencyOffset(waveform(pktOffset + (ind.LSTF(1):ind.LSIG(2))), fs, -coarse);
            pktOffset = double(pktOffset) + double(wlanSymbolTimingEstimate(nonHT, cfg.channelBandwidth));
            if pktOffset < 0 || pktOffset + minPktLen > numel(waveform)
                searchOffset = double(max(0, pktOffset) + round(1.5 * double(ind.LSTF(2))));
                continue;
            end

            absOffset = absoluteBase + pktOffset;
            if absOffset - lastOffset < round(0.5 * ind.LSTF(2))
                stats.duplicates = stats.duplicates + 1;
                searchOffset = double(pktOffset + round(1.5 * double(ind.LSTF(2))));
                continue;
            end

            lltf = helperFrequencyOffset(waveform(pktOffset + (ind.LLTF(1):ind.LLTF(2))), fs, -coarse);
            fine = wlanFineCFOEstimate(lltf, cfg.channelBandwidth);
            cfo = coarse + fine;
            demodLLTF = wlanLLTFDemodulate(lltf, cfg.channelBandwidth);
            chanEstLLTF = wlanLLTFChannelEstimate(demodLLTF, cfg.channelBandwidth);

            htltf = helperFrequencyOffset(waveform(pktOffset + (ind.HTLTF(1):ind.HTLTF(2))), fs, -cfo);
            htltfDemod = wlanHTLTFDemodulate(htltf, baseCfg);
            chanEst = wlanHTLTFChannelEstimate(htltfDemod, baseCfg);
            htHead = helperFrequencyOffset(waveform(pktOffset + (ind.HTData(1):ind.HTData(1) + Ns - 1)), fs, -cfo);
            nVar = htNoiseEstimate(htHead, chanEst, baseCfg);

            formatSamples = helperFrequencyOffset(waveform(pktOffset + ind.LLTF(2) + (1:3*Ns)), fs, -cfo);
            wFmt = warning('off', 'all');
            format = wlanFormatDetect(formatSamples, chanEstLLTF, nVar, cfg.channelBandwidth);
            warning(wFmt);
            if ~strcmp(format, 'HT-MF')
                searchOffset = double(pktOffset + round(1.5 * double(ind.LSTF(2))));
                continue;
            end
            stats.htmf = stats.htmf + 1;

            htsig = helperFrequencyOffset(waveform(pktOffset + (ind.HTSIG(1):ind.HTSIG(2))), fs, -cfo);
            [htsigBits, failCheck] = wlanHTSIGRecover(htsig, chanEstLLTF, nVar, cfg.channelBandwidth);
            if failCheck
                searchOffset = double(pktOffset + round(1.5 * double(ind.LSTF(2))));
                continue;
            end
            stats.htsig = stats.htsig + 1;
            [mcs, psduLength, ~, validData] = helperInterpretHTSIG(htsigBits, fs);
            if ~validData || mcs ~= opt.ExpectedMCS || ...
                    ~(psduLength == opt.ExpectedPSDULength || psduLength == 254 || psduLength == 250)
                searchOffset = double(pktOffset + round(1.5 * double(ind.LSTF(2))));
                continue;
            end
            stats.target = stats.target + 1;

            if psduLength == baseCfg.PSDULength
                rxCfg = baseCfg;
                dataInd = baseDataInd;
            else
                rxCfg = baseCfg;
                rxCfg.PSDULength = psduLength;
                dataInd = double(wlanFieldIndices(rxCfg, 'HT-DATA'));
            end
            if pktOffset + dataInd(2) > numel(waveform), break; end
            packet = helperFrequencyOffset(waveform(pktOffset + (1:dataInd(2))), fs, -cfo);
            htdata = packet(dataInd(1):dataInd(2));
            recoverTracking = opt.PilotPhaseTracking;
            if strcmpi(recoverTracking, 'ModuloPiLinear')
                htdata = applyModuloPiLinearTracking(htdata, chanEst, rxCfg, opt.OFDMSymbolOffset);
                recoverTracking = 'None';
            end
            stats.complete = stats.complete + 1;

            [~, hardCell, ~, ~, hardMetric] = decode_pd_core(htdata, chanEst, nVar, rxCfg, ...
                cfg.N_tbps, opt.StartSymbolInd, tagDataLength, ...
                'PilotPhaseTracking', recoverTracking, 'OFDMSymbolOffset', opt.OFDMSymbolOffset, ...
                'CaptureConfig', cfg);

            hardBits = hardCell{1}(:);
            hardOk = numel(hardBits) == tagDataLength;
            stats.hardDecoded = stats.hardDecoded + hardOk;

            rec = emptyRecord();
            rec.packetIndex = numel(records) + 1;
            rec.sampleOffset = absOffset;
            rec.timeSec = absOffset / fs;
            rec.mcs = mcs; rec.psduLength = psduLength;
            rec.coarseCfoHz = coarse; rec.fineCfoHz = fine; rec.noiseVariance = nVar;
            rec.hardOk = hardOk; rec.softOk = false;
            rec.decode_time_s = NaN;
            if isstruct(hardMetric) && isfield(hardMetric, 'decode_time_s')
                rec.decode_time_s = hardMetric.decode_time_s;
            end
            rec.hardBits = bitsText(hardBits);
            rec.hardErrors = countErrors(hardBits, tagTruth);
            records(end+1, 1) = rec; %#ok<AGROW>
            if opt.SaveEvidence && isstruct(hardMetric) && isfield(hardMetric, 'codedHardBits')
                hardEvidence{end+1, 1} = hardMetric.codedHardBits; %#ok<AGROW>
            end

            lastOffset = absOffset;
            searchOffset = double(pktOffset + double(dataInd(2)));
        catch ME
            stats.failures = stats.failures + 1;
            stats.lastError = string(ME.message);
            searchOffset = double(pktOffset + round(1.5 * double(ind.LSTF(2))));
        end
    end
    keep = min(overlapSamples, numel(waveform));
    prevTail = waveform(end - keep + 1:end);
    if numel(records) >= opt.MaxPackets, break; end
end

tableOut = struct2table(records);
hardDen = tagDataLength * sum(tableOut.hardOk);
summary = struct();
summary.iqFile = string(iqFile); summary.mode = string(cfg.mode);
summary.tagTruth = string(truthText); summary.startSymbolInd = opt.StartSymbolInd;
summary.tagDataLength = tagDataLength;
summary.durationSec = numel(rxIQ) / fs;
summary.stats = stats;
summary.numTargetPackets = stats.target;
summary.numCompletePackets = stats.complete;
summary.numHardDecoded = stats.hardDecoded;
summary.hardErrors = sum(tableOut.hardErrors(tableOut.hardOk));
summary.hardDenominator = hardDen;
if hardDen > 0
    summary.hardBer = summary.hardErrors / hardDen;
else
    summary.hardBer = NaN;
end
sourceInfo = dir(iqFile);
summary.capture_config = cfg;
summary.source_bytes = sourceInfo.bytes;
summary.source_datenum = sourceInfo.datenum;

result = struct();
result.table = tableOut;
result.packets = tableOut;
result.summary = summary;
if opt.SaveEvidence
    result.hardEvidence = hardEvidence;
    result.softEvidence = softEvidence;
end

stamp = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
cachePath = fullfile(outputDir, ['decode_result_' stamp '.mat']);
save(cachePath, 'result', '-v7');
end

function tracked = applyModuloPiLinearTracking(htdata, chanEst, cfgHT, ofdmSymbolOffset)
[cfgOFDM, ~, pilotInd] = wlan.internal.wlanGetOFDMConfig( ...
    cfgHT.ChannelBandwidth, cfgHT.GuardInterval, 'HT', cfgHT.NumSpaceTimeStreams);
[~, demodPilots] = wlan.internal.wlanOFDMDemodulate(htdata, cfgOFDM, ofdmSymbolOffset);
numSymbols = size(demodPilots, 2);
referencePilots = wlan.internal.htPilots(numSymbols, 3, ...
    cfgHT.ChannelBandwidth, cfgHT.NumSpaceTimeStreams);
rawCPE = wlan.internal.commonPhaseErrorEstimate( ...
    demodPilots, chanEst(pilotInd, :, :), referencePilots);
continuousModulo = 0.5 * unwrap(2 * rawCPE);
symbolIndex = 0:(numSymbols - 1);
if numSymbols > 1
    slope = median(diff(continuousModulo));
else
    slope = 0;
end
intercept = median(continuousModulo - slope * symbolIndex);
correction = intercept + slope * symbolIndex;
symbolLength = cfgOFDM.FFTLength + cfgOFDM.CyclicPrefixLength;
symbols = reshape(htdata, symbolLength, numSymbols, size(htdata, 2));
symbols = symbols .* reshape(exp(-1i * correction), 1, numSymbols, 1);
tracked = reshape(symbols, [], size(htdata, 2));
end

function out = doubleIndices(s)
fields = fieldnames(s);
out = struct();
for i = 1:numel(fields)
    out.(fields{i}) = double(s.(fields{i}));
end
end

function rec = emptyRecord()
rec = struct('packetIndex', 0, 'sampleOffset', 0, 'timeSec', 0, ...
    'mcs', 0, 'psduLength', 0, 'coarseCfoHz', 0, 'fineCfoHz', 0, ...
    'noiseVariance', 0, 'hardOk', false, 'softOk', false, ...
    'decode_time_s', NaN, 'hardBits', "", 'softBits', "", ...
    'hardErrors', 0, 'softErrors', 0, 'hardMetricNoFlip', "", ...
    'hardMetricFlip', "", 'hardMetricDelta', "", 'softMetricNoFlip', "", ...
    'softMetricFlip', "", 'softMetricDelta', "");
end

function txt = bitsText(b)
if isempty(b), txt = ""; else, txt = string(char('0' + double(b(:).'))); end
end

function errs = countErrors(b, truth)
if numel(b) ~= numel(truth), errs = NaN; else, errs = sum(int8(b(:)) ~= int8(truth(:))); end
end

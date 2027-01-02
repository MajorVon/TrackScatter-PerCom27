function results = run_fig2a(snrList, numTrials)
% =========================================================================
% Default configuration (override via function arguments)
% =========================================================================
default_snrList   = 4:4:20;
default_numTrials = 500;
default_tagLen    = 10;
default_startSym  = 8;
default_seed      = 20260828;
% =========================================================================

    if nargin < 1 || isempty(snrList)
        snrList = default_snrList;
    end
    if nargin < 2 || isempty(numTrials)
        numTrials = default_numTrials;
    end
    rng(default_seed, 'twister');

    expDir = fileparts(mfilename('fullpath'));
    srcDir = fullfile(fileparts(expDir), 'src');
    addpath(srcDir);

    resultsDir = fullfile(expDir, 'results');
    if ~exist(resultsDir, 'dir')
        mkdir(resultsDir);
    end

    cfg = BackscatterSimConfig();
    cfg.MCS = 0;
    cfg.ChannelCoding = 'BCC';
    cfg.PilotPhaseTracking = 'None';
    cfg.SNR = 30;
    cfg.numTrials = numTrials;
    cfg.tagData_len = default_tagLen;
    cfg.N_tbps = 1;
    cfg.startSymbolInd = default_startSym;
    cfg.decoder = 'post-fec-xor';
    cfg.receiverMode = 'RecodeToDecode';
    cfg = useShortestPacketForTagRegion(cfg);

    cfg = ensureTagFits(cfg);
    setup = simPrepare(cfg);
    actualTagLen = min(cfg.tagData_len, setup.maxTagBits);

    snrList = snrList(:)';
    numSNR = numel(snrList);
    rows = repmat(emptyRow(), numSNR, 1);

    fprintf('=========================================================================\n');
    fprintf('  [Fig2a Dual-Receiver Post-FEC XOR Baseline] Trials=%d | SNR=%s dB | TagLen=%d\n', ...
        cfg.numTrials, mat2str(snrList), actualTagLen);
    fprintf('=========================================================================\n');

    for si = 1:numSNR
        snr = snrList(si);
        counters = initCounters();

        for ti = 1:cfg.numTrials
            tagData = randi([0, 1], actualTagLen, 1, 'int8');
            rx = simTrial(setup, tagData, snr);

            counters.totalPackets = counters.totalPackets + 1;

            if rx.pktDetectFail || rx.ref.pktDetectFail
                counters.packetDetectFail = counters.packetDetectFail + 1;
                continue;
            end

            counters.evaluatedTagBits = counters.evaluatedTagBits + actualTagLen;
            [tagHat, ok] = recoverPostFecXorTag(rx, setup, cfg, actualTagLen);
            if ok
                counters.validTrials = counters.validTrials + 1;
                counters.tagBitErrors = counters.tagBitErrors + tagErrorsPadded(tagHat, tagData, actualTagLen);
            else
                counters.tagBitErrors = counters.tagBitErrors + actualTagLen;
            end
        end

        rows(si) = countersToRow(counters, snr, actualTagLen, cfg.N_tbps, cfg.startSymbolInd);
        fprintf('  -> [%2d/%2d] SNR = %2.0f dB: Tag BER = %8.4f | detectFailRate = %.3f\n', ...
            si, numSNR, snr, rows(si).tagBER, rows(si).packetDetectFailRate);
    end

    results = struct();
    results.config = cfg;
    results.actualTagLen = actualTagLen;
    results.snrList = snrList;
    results.rows = rows;

    outMat = fullfile(resultsDir, 'fig2a_symbol_level_xor_ber_vs_snr.mat');
    outCsv = fullfile(resultsDir, 'fig2a_symbol_level_xor_ber_vs_snr.csv');
    save(outMat, 'results');
    writetable(struct2table(rows), outCsv);

    fprintf('-------------------------------------------------------------------------\n');
    fprintf('  [Fig2a Done] Saved results to: %s\n', outCsv);
    fprintf('=========================================================================\n');
end

function [tagHat, ok] = recoverPostFecXorTag(rx, setup, cfg, actualTagLen)
    tagHat = zeros(actualTagLen, 1, 'int8');
    ok = false;

    try
        bitsRef = wlanHTDataRecoverStandSoftDecoder( ...
            rx.ref.htdata, rx.ref.chanEstHTLTF, rx.ref.nVarHT, setup.cfgHT, ...
            'PilotPhaseTracking', cfg.PilotPhaseTracking);
        bitsBsc = wlanHTDataRecoverStandSoftDecoder( ...
            rx.bsc.htdata, rx.bsc.chanEstHTLTF, rx.bsc.nVarHT, setup.cfgHT, ...
            'PilotPhaseTracking', cfg.PilotPhaseTracking);
    catch
        return;
    end

    bitsRef = int8(bitsRef(:) ~= 0);
    bitsBsc = int8(bitsBsc(:) ~= 0);
    compareLen = min([numel(bitsRef), numel(bitsBsc), 8 * cfg.PSDULength]);
    if compareLen <= 0
        return;
    end

    payloadDiff = xor(bitsRef(1:compareLen), bitsBsc(1:compareLen));
    ndbps = setup.mcsTable.NDBPS;
    blockLen = cfg.N_tbps * ndbps;

    % Decoded PSDU bits exclude the 16 service bits that precede the PSDU in
    % the physical-layer encoder input.
    firstPayloadBit = cfg.startSymbolInd * ndbps - 16 + 1;
    if firstPayloadBit < 1
        firstPayloadBit = 1;
    end

    for k = 1:actualTagLen
        idxStart = firstPayloadBit + (k - 1) * blockLen;
        idxEnd = min(idxStart + blockLen - 1, compareLen);
        if idxStart > compareLen
            return;
        end

        block = payloadDiff(idxStart:idxEnd);
        tagHat(k) = int8(mean(double(block)) >= 0.5);
    end

    ok = true;
end

function cfg = useShortestPacketForTagRegion(cfg)
    minPSDULength = minPsduLengthForSymbols(cfg, cfg.tagData_len * cfg.N_tbps);
    cfg.PSDULength = minPSDULength;
    cfg.MSDULength = max(1, cfg.PSDULength - 28);
end

function psduLen = minPsduLengthForSymbols(cfg, tagRegionSymbols)
    tempCfg = wlanHTConfig;
    tempCfg.ChannelBandwidth = cfg.ChannelBandwidth;
    tempCfg.NumTransmitAntennas = cfg.NumTransmitAntennas;
    tempCfg.NumSpaceTimeStreams = cfg.NumSpaceTimeStreams;
    tempCfg.PSDULength = max(1, cfg.PSDULength);
    tempCfg.MCS = cfg.MCS;
    tempCfg.ChannelCoding = cfg.ChannelCoding;

    mcsTable = wlan.internal.getRateTable(tempCfg);
    needSymbols = cfg.startSymbolInd + 2 + tagRegionSymbols;
    psduLen = ceil((needSymbols * mcsTable.NDBPS - 22) / 8);
    psduLen = max(psduLen, 29);
end

function cfg = ensureTagFits(cfg)
    setup = simPrepare(cfg);
    if setup.maxTagBits >= cfg.tagData_len
        return;
    end

    mcsTable = wlan.internal.getRateTable(setup.cfgHT);
    needSymbols = cfg.startSymbolInd + 2 + cfg.tagData_len * cfg.N_tbps;
    minPSDULength = ceil((needSymbols * mcsTable.NDBPS - 22) / 8);
    cfg.PSDULength = max(cfg.PSDULength, minPSDULength);
    cfg.MSDULength = cfg.PSDULength - 28;
end

function nerr = tagErrorsPadded(candidate, truth, tagLen)
    truth = int8(truth(:));
    candidate = int8(candidate(:));
    if isempty(candidate)
        nerr = tagLen;
        return;
    end
    m = min(tagLen, numel(candidate));
    nerr = sum(candidate(1:m) ~= truth(1:m)) + (tagLen - m);
end

function counters = initCounters()
    counters = struct();
    counters.totalPackets = 0;
    counters.evaluatedTagBits = 0;
    counters.packetDetectFail = 0;
    counters.validTrials = 0;
    counters.tagBitErrors = 0;
end

function row = emptyRow()
    row = struct();
    row.SNR = NaN;
    row.numTrials = NaN;
    row.tagLen = NaN;
    row.N_tbps = NaN;
    row.startSymbolInd = NaN;
    row.tagBER = NaN;
    row.packetDetectFailRate = NaN;
    row.validTrialRate = NaN;
end

function row = countersToRow(c, snr, tagLen, N_tbps, startSymbolInd)
    row = emptyRow();
    row.SNR = snr;
    row.numTrials = c.totalPackets;
    row.tagLen = tagLen;
    row.N_tbps = N_tbps;
    row.startSymbolInd = startSymbolInd;
    row.tagBER = safeDiv(c.tagBitErrors, c.evaluatedTagBits);
    row.packetDetectFailRate = safeDiv(c.packetDetectFail, c.totalPackets);
    row.validTrialRate = safeDiv(c.validTrials, c.totalPackets);
end

function y = safeDiv(num, den)
    if den == 0
        y = NaN;
    else
        y = num / den;
    end
end

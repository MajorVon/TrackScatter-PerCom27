function results = run_fig2b(snrList, numTrials)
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
    cfg.MSDULength = 122;
    cfg.PSDULength = 150;
    cfg.MCS = 0;
    cfg.ChannelCoding = 'BCC';
    cfg.PilotPhaseTracking = 'None';
    cfg.SNR = 30;
    cfg.numTrials = numTrials;
    cfg.tagData_len = default_tagLen;
    cfg.N_tbps = 1;
    cfg.startSymbolInd = default_startSym;
    cfg.decoder = 'CrcEnu';
    cfg.receiverMode = 'single';

    cfg = ensureTagFits(cfg);
    setup = simPrepare(cfg);
    actualTagLen = min(cfg.tagData_len, setup.maxTagBits);

    snrList = snrList(:).';
    rows = repmat(emptyRow(), numel(snrList), 1);

    fprintf('=========================================================================\n');
    fprintf('  [Fig2b Single-Receiver CrcEnu + CRC Baseline] Trials=%d | SNR=%s dB | TagLen=%d\n', ...
        cfg.numTrials, mat2str(snrList), actualTagLen);
    fprintf('=========================================================================\n');

    for si = 1:numel(snrList)
        snr = snrList(si);
        counters = initCounters();

        for ti = 1:cfg.numTrials
            tagData = randi([0, 1], actualTagLen, 1, 'int8');
            rx = simTrial(setup, tagData, snr);

            counters.totalPackets = counters.totalPackets + 1;
            counters.totalTagBits = counters.totalTagBits + actualTagLen;

            if rx.pktDetectFail
                counters.packetDetectFail = counters.packetDetectFail + 1;
                counters.tagBitErrors = counters.tagBitErrors + 0.5 * actualTagLen;
                continue;
            end

            [bitsCell, tagCell] = recoverCrcEnuCandidates(rx, setup, cfg);
            [crcPass, recoveredTag] = selectCrcCandidate(bitsCell, tagCell, setup, cfg, actualTagLen);

            if crcPass
                counters.crcPass = counters.crcPass + 1;
                counters.tagBitErrors = counters.tagBitErrors + ...
                    tagErrorsPadded(recoveredTag, tagData, actualTagLen);
            else
                counters.crcFail = counters.crcFail + 1;
                counters.tagBitErrors = counters.tagBitErrors + 0.5 * actualTagLen;
            end
        end

        rows(si) = countersToRow(counters, snr, actualTagLen);
        fprintf('  -> [%2d/%2d] SNR = %2.0f dB: Tag BER = %8.4f | crcPassRate = %.3f\n', ...
            si, numel(snrList), snr, rows(si).tagBER, rows(si).crcPassRate);
    end

    results = struct();
    results.config = cfg;
    results.actualTagLen = actualTagLen;
    results.snrList = snrList;
    results.rows = rows;

    outMat = fullfile(resultsDir, 'fig2b_single_receiver_crc_enu_ber_vs_snr.mat');
    outCsv = fullfile(resultsDir, 'fig2b_single_receiver_crc_enu_ber_vs_snr.csv');
    save(outMat, 'results');
    writetable(struct2table(rows), outCsv);

    fprintf('-------------------------------------------------------------------------\n');
    fprintf('  [Fig2b Done] Saved results to: %s\n', outCsv);
    fprintf('=========================================================================\n');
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

function [bitsCell, tagCell] = recoverCrcEnuCandidates(rx, setup, cfg)
    try
        [bitsCell, tagCell, ~] = wlanHTDataRecoverCrcEnuDecoder( ...
            rx.htdata, rx.chanEstHTLTF, rx.nVarHT, setup.cfgHT, ...
            cfg.N_tbps, cfg.startSymbolInd, cfg.tagData_len, ...
            'PilotPhaseTracking', cfg.PilotPhaseTracking);
    catch
        bitsCell = {};
        tagCell = {};
    end
end

function [crcPass, bestTag] = selectCrcCandidate(bitsCell, tagCell, setup, cfg, actualTagLen)
    crcPass = false;
    bestTag = [];

    for ci = 1:numel(bitsCell)
        bits = bitsCell{ci};
        if numel(bits) < 8 * cfg.PSDULength
            continue;
        end

        [~, err] = setup.CRCdetect(double(bits(1:8 * cfg.PSDULength)));
        if ~err
            crcPass = true;
            if ci <= numel(tagCell)
                bestTag = tagCell{ci};
                bestTag = bestTag(1:min(actualTagLen, numel(bestTag)));
            end
            return;
        end
    end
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
    counters.totalTagBits = 0;
    counters.packetDetectFail = 0;
    counters.crcPass = 0;
    counters.crcFail = 0;
    counters.tagBitErrors = 0;
end

function row = emptyRow()
    row = struct();
    row.SNR = NaN;
    row.numTrials = NaN;
    row.tagLen = NaN;
    row.tagBER = NaN;
    row.crcPassRate = NaN;
    row.crcFailRate = NaN;
    row.packetDetectFailRate = NaN;
end

function row = countersToRow(c, snr, tagLen)
    row = emptyRow();
    row.SNR = snr;
    row.numTrials = c.totalPackets;
    row.tagLen = tagLen;
    row.tagBER = c.tagBitErrors / c.totalTagBits;
    row.crcPassRate = c.crcPass / c.totalPackets;
    row.crcFailRate = c.crcFail / c.totalPackets;
    row.packetDetectFailRate = c.packetDetectFail / c.totalPackets;
end

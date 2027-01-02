function results = runDecoder(decoderName, rx, setup, cfg)
%RUNDECODER Unified decoder dispatch for the end-to-end simulation.
%
%   Supported decoderName:
%     'RecodeToDecode'   - dual-receiver Recode-to-Decode method
%     'PairwiseDecode' - single-receiver Pairwise Decode method
%     'CrcEnu'  - recover-then-decode baseline
%     'StandSoftDecoder'    - standard soft WiFi payload decoder, no tag decoding

    results = initDecoderResults();

    if rx.pktDetectFail
        results.failReason = 'backscatter packet detection failed';
        return;
    end

    switch decoderName
        case 'RecodeToDecode'
            results = runRecodeToDecode(rx, setup, cfg, results);

        case 'CrcEnu'
            results = runCrcEnuDecoder(rx, setup, cfg, results);

        case 'PairwiseDecode'
            results = runPairwiseDecode(rx, setup, cfg, results);

        case 'StandSoftDecoder'
            results = runStandSoftDecoder(rx, setup, cfg, results);

        otherwise
            error('Unknown decoder: %s', decoderName);
    end

    if ~isempty(results.payload)
        hexChars = sprintf('%02x ', results.payload);
        results.payloadHex = hexChars(1:end-1);
    end
end

%% ------------------------------------------------------------------------
function results = initDecoderResults()

    results = struct();
    results.success = false;
    results.usable = false;
    results.failReason = '';
    results.tagBits = [];
    results.payload = [];
    results.payloadHex = '';
    results.decodeTime = 0;
    results.verifyTime = 0;
    results.totalTime = 0;
    results.numCandidates = 0;
    results.methodInfo = struct();

end

%% ------------------------------------------------------------------------
function results = runRecodeToDecode(rx, setup, cfg, results)

    if ~isfield(rx, 'ref') || ~isfield(rx, 'bsc') || ...
            rx.ref.pktDetectFail || rx.bsc.pktDetectFail
        results.failReason = 'RecodeToDecode receiver packet detection failed';
        return;
    end

    cfgHT = setup.cfgHT;
    actualTagLen = min(cfg.tagData_len, setup.maxTagBits);

    tDecode = tic;
    [bitsCell, tagDataCell, ~, r2Info] = wlanHTDataRecoverRecodeToDecode( ...
        rx.ref, rx.bsc, cfgHT, cfg.N_tbps, cfg.startSymbolInd, cfg.tagData_len, ...
        'PilotPhaseTracking', cfg.PilotPhaseTracking, ...
        'ScramblerInitialization', cfg.scramblerInitialization);
    results.decodeTime = toc(tDecode);

    results.verifyTime = 0;
    results.totalTime = results.decodeTime;
    results.numCandidates = length(bitsCell);
    results.usable = true;
    results.methodInfo = r2Info;

    if ~isempty(tagDataCell) && ~isempty(tagDataCell{1})
        results.tagBits = tagDataCell{1}(1:min(actualTagLen, length(tagDataCell{1})));
        results.success = true;
    else
        results.tagBits = zeros(actualTagLen, 1, 'int8');
        results.success = false;
        results.failReason = 'RecodeToDecode returned no tag bits';
    end

end

%% ------------------------------------------------------------------------
function results = runCrcEnuDecoder(rx, setup, cfg, results)

    cfgHT = setup.cfgHT;
    actualTagLen = min(cfg.tagData_len, setup.maxTagBits);

    tDecode = tic;
    [bitsCell, tagDataCell, ~] = wlanHTDataRecoverCrcEnuDecoder( ...
        rx.htdata, rx.chanEstHTLTF, rx.nVarHT, cfgHT, cfg.N_tbps, ...
        cfg.startSymbolInd, cfg.tagData_len, ...
        'PilotPhaseTracking', cfg.PilotPhaseTracking);
    results.decodeTime = toc(tDecode);

    tVerify = tic;
    [flag, tagBits, payloadBytes] = crcScreen( ...
        bitsCell, tagDataCell, setup.CRCdetect, cfg.PSDULength, actualTagLen);
    results.verifyTime = toc(tVerify);
    results.totalTime = results.decodeTime + results.verifyTime;

    results.success = flag;
    results.usable = flag;
    results.tagBits = tagBits;
    results.payload = payloadBytes;
    results.numCandidates = length(bitsCell);

    if ~flag
        results.failReason = 'no CRC-enumeration candidate passed CRC';
    end

end

%% ------------------------------------------------------------------------
function results = runPairwiseDecode(rx, setup, cfg, results)

    cfgHT = setup.cfgHT;
    actualTagLen = min(cfg.tagData_len, setup.maxTagBits);

    tDecode = tic;
    [bitsCell, tagDataCell, ~] = wlanHTDataRecoverHardPDecoder( ...
        rx.htdata, rx.chanEstHTLTF, rx.nVarHT, cfgHT, cfg.N_tbps, ...
        cfg.startSymbolInd, cfg.tagData_len, ...
        'PilotPhaseTracking', cfg.PilotPhaseTracking);
    results.decodeTime = toc(tDecode);

    results.verifyTime = 0;
    results.totalTime = results.decodeTime;
    results.numCandidates = length(bitsCell);
    results.usable = true;

    if ~isempty(tagDataCell) && ~isempty(tagDataCell{1})
        results.tagBits = tagDataCell{1}(1:min(actualTagLen, length(tagDataCell{1})));
        results.success = true;
    else
        results.tagBits = zeros(actualTagLen, 1, 'int8');
        results.success = false;
        results.failReason = 'PairwiseDecode returned no tag bits';
    end

end

%% ------------------------------------------------------------------------
function results = runStandSoftDecoder(rx, setup, cfg, results)

    cfgHT = setup.cfgHT;

    tDecode = tic;
    [rxPSDU, ~, ~] = wlanHTDataRecoverStandSoftDecoder( ...
        rx.htdata, rx.chanEstHTLTF, rx.nVarHT, cfgHT, ...
        'PilotPhaseTracking', cfg.PilotPhaseTracking);
    results.decodeTime = toc(tDecode);
    results.numCandidates = 1;

    tVerify = tic;
    if length(rxPSDU) >= 8*cfg.PSDULength
        [payloadBytes, err] = setup.CRCdetect(double(rxPSDU(1:8*cfg.PSDULength)));
        results.success = ~err;
        if ~err
            results.payload = payloadBytes;
            results.usable = true;
        else
            results.failReason = 'standard payload CRC failed';
        end
    else
        results.failReason = 'standard payload too short';
    end
    results.verifyTime = toc(tVerify);
    results.totalTime = results.decodeTime + results.verifyTime;

end

%% ------------------------------------------------------------------------
function [flag, bestTag, bestPayload] = crcScreen(bitsCell, tagDataCell, CRCdetect, PSDULength, actualTagLen)
%CRCSCREEN Select the CrcEnu-decoder candidate that passes CRC.

    flag = false;
    bestTag = [];
    bestPayload = [];
    bestTagLenDiff = inf;

    for c = 1:length(bitsCell)
        if length(bitsCell{c}) ~= 8*PSDULength
            continue;
        end
        [payloadBytes, err] = CRCdetect(double(bitsCell{c}));
        if ~err
            flag = true;
            currTag = tagDataCell{c};
            currDiff = abs(length(currTag) - actualTagLen);
            if currDiff < bestTagLenDiff
                bestTagLenDiff = currDiff;
                bestTag = currTag;
                bestPayload = payloadBytes;
            end
        end
    end

end

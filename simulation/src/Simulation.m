function results = Simulation(cfg)
%SIMULATION Unified Monte Carlo simulation driver for 802.11n backscatter.
%
%   Runs static waveform setup (simPrepare), executes cfg.numTrials trials
%   of backscatter modulation, AWGN channel, and tag/payload decoding,
%   and returns a summary struct array over cfg.tagData_len.
    if nargin < 1 || isempty(cfg)
        cfg = BackscatterSimConfig();
    end

    %% Ensure tagData_len is a row vector for uniform looping
    tagLens = cfg.tagData_len(:)';
    numLens = length(tagLens);
    directTagDecoder = isDirectTagDecoder(cfg.decoder);
    results = struct('tagLen', {}, 'crcPass', {}, 'tagMatch', {}, 'tagBER', {}, ...
        'avgTime', {}, 'maxTime', {}, 'attempts', {}, 'pktDetectOk', {}, ...
        'usableTrials', {}, 'usableRate', {}, 'decodeSuccessRate', {}, ...
        'tagMatchUsable', {}, 'tagBERAttempt', {});

    fprintf('\n========== %s Simulation (SNR=%d dB, %s) ==========\n', ...
        cfg.decoder, cfg.SNR, iif(cfg.enumerateTags, 'enumerate', sprintf('%d trials', cfg.numTrials)));

    setup = simPrepare(cfg);

    for li = 1:numLens
        tagData_len = tagLens(li);
        actualTagLen = min(tagData_len, setup.maxTagBits);

        if actualTagLen <= 0
            fprintf('  [SKIP] tagData_len=%d: no room in packet (maxTagBits=%d)\n', tagData_len, setup.maxTagBits);
            continue;
        end

        %% Determine trial count and tag data generator
        if cfg.enumerateTags
            numTrialsLocal = 2^actualTagLen;
            getTagData = @(ii) double(dec2bin(ii-1, actualTagLen)' - '0');
        else
            numTrialsLocal = cfg.numTrials;
            getTagData = @(ii) randi([0, 1], actualTagLen, 1);
        end

        if numTrialsLocal == 0
            continue;
        end

        cnt_crc = 0;
        cnt_decodeSuccess = 0;
        cnt_tag = 0;
        cnt_tag_usable = 0;
        cnt_bitErrorsUsable = 0;
        cnt_bitErrorsAttempt = 0;
        cnt_pktDetectOk = 0;
        cnt_usableTrials = 0;
        timeCost = 0;
        timeMax = 0;

        for ii = 1:numTrialsLocal
            tagData = getTagData(ii);

            rx = simTrial(setup, tagData, cfg.SNR);
            decResults = runDecoder(cfg.decoder, rx, setup, cfg);

            timeMax = max(timeMax, decResults.totalTime);
            timeCost = timeCost + decResults.totalTime;

            if ~rx.pktDetectFail
                cnt_pktDetectOk = cnt_pktDetectOk + 1;
            end

            if decResults.success
                cnt_decodeSuccess = cnt_decodeSuccess + 1;
                if ~directTagDecoder
                    cnt_crc = cnt_crc + 1;
                end
            end

            if decResults.usable && length(decResults.tagBits) >= actualTagLen
                cnt_usableTrials = cnt_usableTrials + 1;
                decodedTag = decResults.tagBits(1:actualTagLen);
                bitErrors = sum(tagData ~= decodedTag);
                cnt_bitErrorsUsable = cnt_bitErrorsUsable + bitErrors;
                cnt_bitErrorsAttempt = cnt_bitErrorsAttempt + bitErrors;
                if all(tagData == decodedTag)
                    cnt_tag = cnt_tag + 1;
                    cnt_tag_usable = cnt_tag_usable + 1;
                end
            else
                cnt_bitErrorsAttempt = cnt_bitErrorsAttempt + actualTagLen;
            end
        end

        if cnt_usableTrials > 0
            tagBER = cnt_bitErrorsUsable / (cnt_usableTrials * actualTagLen);
            tagMatchUsable = cnt_tag_usable / cnt_usableTrials;
        else
            tagBER = 1;
            tagMatchUsable = 0;
        end

        results(li).tagLen = tagData_len;
        results(li).crcPass = cnt_crc / numTrialsLocal;
        results(li).decodeSuccessRate = cnt_decodeSuccess / numTrialsLocal;
        results(li).tagMatch = cnt_tag / numTrialsLocal;
        results(li).tagBER = tagBER;
        results(li).tagBERAttempt = cnt_bitErrorsAttempt / (numTrialsLocal * actualTagLen);
        results(li).avgTime = timeCost / numTrialsLocal;
        results(li).maxTime = timeMax;
        results(li).attempts = numTrialsLocal;
        results(li).pktDetectOk = cnt_pktDetectOk;
        results(li).usableTrials = cnt_usableTrials;
        results(li).usableRate = cnt_usableTrials / numTrialsLocal;
        results(li).tagMatchUsable = tagMatchUsable;

        if directTagDecoder
            fprintf('tagLen=%-3d  Usable=%.2f  TagMatch=%.2f  TagBER=%.4f  AttemptBER=%.4f  AvgTime=%.4fs  MaxTime=%.4fs\n', ...
                tagData_len, results(li).usableRate, results(li).tagMatch, results(li).tagBER, ...
                results(li).tagBERAttempt, results(li).avgTime, results(li).maxTime);
        else
            fprintf('tagLen=%-3d  CRC=%.2f  Usable=%.2f  TagMatch=%.2f  TagBER=%.4f  AttemptBER=%.4f  AvgTime=%.4fs  MaxTime=%.4fs\n', ...
                tagData_len, results(li).crcPass, results(li).usableRate, results(li).tagMatch, ...
                results(li).tagBER, results(li).tagBERAttempt, results(li).avgTime, results(li).maxTime);
        end
    end

    %% Print summary table
    if directTagDecoder
        fprintf('\n%-8s %-10s %-10s %-10s %-12s %-12s %-12s\n', ...
            'tagLen', 'Usable', 'TagMatch', 'TagBER', 'AttemptBER', 'AvgTime(s)', 'MaxTime(s)');
        fprintf('------------------------------------------------------------------------------------------\n');
        for k = 1:length(results)
            if ~isempty(results(k).tagLen)
                fprintf('%-8d %-10.2f %-10.2f %-10.4f %-12.4f %-12.4f %-12.4f\n', ...
                    results(k).tagLen, results(k).usableRate, results(k).tagMatch, ...
                    results(k).tagBER, results(k).tagBERAttempt, results(k).avgTime, results(k).maxTime);
            end
        end
    else
        fprintf('\n%-8s %-10s %-10s %-10s %-10s %-12s %-12s %-12s\n', ...
            'tagLen', 'CRC Pass', 'Usable', 'TagMatch', 'TagBER', 'AttemptBER', 'AvgTime(s)', 'MaxTime(s)');
        fprintf('----------------------------------------------------------------------------------------------------\n');
        for k = 1:length(results)
            if ~isempty(results(k).tagLen)
                fprintf('%-8d %-10.2f %-10.2f %-10.2f %-10.4f %-12.4f %-12.4f %-12.4f\n', ...
                    results(k).tagLen, results(k).crcPass, results(k).usableRate, ...
                    results(k).tagMatch, results(k).tagBER, results(k).tagBERAttempt, ...
                    results(k).avgTime, results(k).maxTime);
            end
        end
    end
    fprintf('================================================================================\n');
end

%% ------------------------------------------------------------------------
function out = iif(cond, a, b)
    if cond, out = a; else, out = b; end
end

function tf = isDirectTagDecoder(decoderName)
    tf = strcmp(decoderName, 'RecodeToDecode') || strcmp(decoderName, 'PairwiseDecode');
end

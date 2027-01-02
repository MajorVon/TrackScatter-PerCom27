function results = run_fig13(snrList, numTrials)
% =========================================================================
% Default configuration (override via function arguments)
% =========================================================================
default_snrList   = 4:2:20;
default_numTrials = 1000;
default_startSym  = 8;
default_seed      = 20260704;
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

    cfg = BackscatterSimConfig();
    cfg.MCS = 0;
    cfg.ChannelCoding = 'BCC';
    cfg.PilotPhaseTracking = 'None';
    cfg.N_tbps = 1;
    cfg.startSymbolInd = 8;
    cfg.tagData_len = 2;
    cfg.numTrials = numTrials;
    cfg.receiverMode = 'single';
    cfg.decoder = 'StandSoftDecoder';

    snrList = snrList(:).';
    true0Hyp0Metric = nan(numTrials, numel(snrList));
    true0Hyp1Metric = nan(numTrials, numel(snrList));
    true1Hyp0Metric = nan(numTrials, numel(snrList));
    true1Hyp1Metric = nan(numTrials, numel(snrList));
    packetDetectFail = false(numTrials, numel(snrList));

    fprintf('=========================================================================\n');
    fprintf('  [Fig13 Soft-LLR Viterbi Path Metric Simulation] Trials=%d | SNR=%s dB\n', ...
        numTrials, mat2str(snrList));
    fprintf('=========================================================================\n');

    for si = 1:numel(snrList)
        snr = snrList(si);

        for ti = 1:numTrials
            setup = simPrepare(cfg);

            rx = simTrial(setup, int8([0; 1]), snr);
            [metrics, detectFail] = pathMetricsFromRx(rx.bsc, setup, cfg);
            packetDetectFail(ti, si) = detectFail;
            if ~detectFail
                true0Hyp0Metric(ti, si) = metrics(1, 1);
                true0Hyp1Metric(ti, si) = metrics(1, 2);
                true1Hyp0Metric(ti, si) = metrics(2, 1);
                true1Hyp1Metric(ti, si) = metrics(2, 2);
            end
        end

        t0_h0 = mean(true0Hyp0Metric(:, si), 'omitnan');
        t0_h1 = mean(true0Hyp1Metric(:, si), 'omitnan');
        t1_h0 = mean(true1Hyp0Metric(:, si), 'omitnan');
        t1_h1 = mean(true1Hyp1Metric(:, si), 'omitnan');
        failPkt = mean(packetDetectFail(:, si));
        fprintf('  -> [%2d/%2d] SNR = %2.0f dB: Tag0(hyp0=%.2f, hyp1=%.2f) | Tag1(hyp0=%.2f, hyp1=%.2f) | detectFail=%.3f\n', ...
            si, numel(snrList), snr, t0_h0, t0_h1, t1_h0, t1_h1, failPkt);
    end

    true0Margin = true0Hyp1Metric - true0Hyp0Metric;
    true1Margin = true1Hyp0Metric - true1Hyp1Metric;
    summary = summarizeResults(snrList, true0Hyp0Metric, true0Hyp1Metric, ...
        true1Hyp0Metric, true1Hyp1Metric, true0Margin, true1Margin, ...
        packetDetectFail);

    results = struct();
    results.config = cfg;
    results.metricType = 'bounded-soft-hamming';
    results.metricDefinition = ['Bounded confidence-weighted soft-Hamming ', ...
        'metric from coded LLRs'];
    results.numTrials = numTrials;
    results.snrList = snrList;
    results.true0Hyp0Metric = true0Hyp0Metric;
    results.true0Hyp1Metric = true0Hyp1Metric;
    results.true1Hyp0Metric = true1Hyp0Metric;
    results.true1Hyp1Metric = true1Hyp1Metric;
    results.true0Margin = true0Margin;
    results.true1Margin = true1Margin;
    results.noiseMetric = true0Hyp0Metric;
    results.illegalMetric = true1Hyp0Metric;
    results.tag0Metric = true0Hyp0Metric;
    results.tag1Metric = true1Hyp0Metric;
    results.metricMargin = true1Hyp0Metric - true0Hyp0Metric;
    results.packetDetectFail = packetDetectFail;
    results.summary = summary;

    matPath = fullfile(expDir, 'results', 'figure13_bcc_noise_vs_illegal_results.mat');
    noiseMetric = true0Hyp0Metric;
    illegalMetric = true1Hyp0Metric;
    tag0Metric = true0Hyp0Metric;
    tag1Metric = true1Hyp0Metric;
    metricMargin = true1Hyp0Metric - true0Hyp0Metric;
    save(matPath, 'results', 'summary', 'snrList', 'noiseMetric', ...
        'illegalMetric', 'tag0Metric', 'tag1Metric', 'metricMargin', ...
        'true0Hyp0Metric', 'true0Hyp1Metric', 'true1Hyp0Metric', ...
        'true1Hyp1Metric', 'true0Margin', 'true1Margin', ...
        'packetDetectFail');

    csvPath = fullfile(expDir, 'results', 'figure13_bcc_noise_vs_illegal_results.csv');
    writetable(struct2table(summary), csvPath);

    fprintf('-------------------------------------------------------------------------\n');
    fprintf('  [Fig13 Done] Saved results to: %s\n', csvPath);
    fprintf('=========================================================================\n');
end

function [metrics, detectFail] = pathMetricsFromRx(rxOne, setup, cfg)
    metrics = nan(cfg.tagData_len, 2);
    detectFail = rxOne.pktDetectFail;
    if detectFail
        return;
    end

    try
        soft = recoverCodedSoftBits(rxOne, setup, cfg);
        % Match the soft-LLR sign convention used by the PD decoder.
        softLLR = -double(soft(:));
        metrics = pairedDecodeBlockMetrics(softLLR, setup.mcsTable.Rate, ...
            cfg.N_tbps, cfg.startSymbolInd, cfg.tagData_len, ...
            setup.mcsTable.NCBPS, [0; 1], 'bounded-soft-hamming');
    catch
        detectFail = true;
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
        ofdmDemodData = wlan.internal.commonPhaseErrorCorrect(ofdmDemodData, cpe);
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

    qamDemodOut = wlanConstellationDemap(eqDataSym, rxOne.nVarHT, mcsTable.NBPSCS);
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

function metrics = pairedDecodeBlockMetrics(codedInput, rate, N_tbps, ...
        startSymbolInd, tagDataLen, numCBPSS, trueTagBits, metricType)
    if rate ~= 1/2
        error('Only rate-1/2 BCC is supported by this Fig.13 script.');
    end

    numStates = 64;
    numSteps = numel(codedInput) / 2;
    bitsPerBlock = N_tbps * numCBPSS;
    stepsPerBlock = bitsPerBlock / 2;
    tagStartStep = round((startSymbolInd * numCBPSS) / 2) + 1;

    [nextState, outBits] = build80211BCCTrellis();
    pathMetric = inf(numStates, 1);
    pathMetric(1) = 0;

    if tagStartStep > 1
        pathMetric = viterbiMetricBlock(nextState, outBits, pathMetric, ...
            codedInput, 1, tagStartStep - 1, false, metricType);
    end

    metrics = nan(tagDataLen, 2);
    currentStep = tagStartStep;

    for tagIdx = 1:tagDataLen
        if currentStep > numSteps
            break;
        end

        blockEnd = min(currentStep + stepsPerBlock - 1, numSteps);
        baseMetric = min(pathMetric);
        nextMetricHyp0 = viterbiMetricBlock(nextState, outBits, pathMetric, ...
            codedInput, currentStep, blockEnd, false, metricType);
        nextMetricHyp1 = viterbiMetricBlock(nextState, outBits, pathMetric, ...
            codedInput, currentStep, blockEnd, true, metricType);
        metrics(tagIdx, 1) = min(nextMetricHyp0) - baseMetric;
        metrics(tagIdx, 2) = min(nextMetricHyp1) - baseMetric;

        if trueTagBits(tagIdx) == 0
            pathMetric = nextMetricHyp0;
        else
            pathMetric = nextMetricHyp1;
        end

        currentStep = blockEnd + 1;
    end
end

function pathMetric = viterbiMetricBlock(nextState, outBits, initMetric, ...
        codedInput, blockStart, blockEnd, flip, metricType)
    numStates = 64;
    pathMetric = initMetric;

    for stepIdx = blockStart:blockEnd
        rx0 = codedInput(2*stepIdx - 1);
        rx1 = codedInput(2*stepIdx);
        if strcmp(metricType, 'bounded-soft-hamming')
            % Positive LLR favors coded bit 1. The confidence weight is
            % bounded in [0, 1] and approaches hard Hamming weighting at
            % high SNR.
            confidence0 = tanh(abs(rx0) / 2);
            confidence1 = tanh(abs(rx1) / 2);
            rxBit0 = rx0 > 0;
            rxBit1 = rx1 > 0;
            if flip
                rxBit0 = ~rxBit0;
                rxBit1 = ~rxBit1;
            end
        else
            rxBit0 = rx0;
            rxBit1 = rx1;
            if flip
                rxBit0 = ~rxBit0;
                rxBit1 = ~rxBit1;
            end
        end

        newMetric = inf(numStates, 1);
        for s = 0:numStates-1
            if isinf(pathMetric(s+1))
                continue;
            end

            for u = 0:1
                ns = double(nextState(s+1, u+1));
                e0 = logical(outBits(s+1, u+1, 1));
                e1 = logical(outBits(s+1, u+1, 2));
                if strcmp(metricType, 'bounded-soft-hamming')
                    branchMetric = confidence0 * double(e0 ~= rxBit0) + ...
                        confidence1 * double(e1 ~= rxBit1);
                else
                    branchMetric = double(e0 ~= rxBit0) + ...
                        double(e1 ~= rxBit1);
                end
                candidateMetric = pathMetric(s+1) + branchMetric;

                if candidateMetric < newMetric(ns+1)
                    newMetric(ns+1) = candidateMetric;
                end
            end
        end

        pathMetric = newMetric;
    end
end

function metricOut = bccPathMetricZeroTerminated(rxBits, rate)
    if rate ~= 1/2
        error('Only rate-1/2 BCC is supported by this Fig.13 script.');
    end

    rxBits = rxBits(:);
    if mod(numel(rxBits), 2) ~= 0
        error('The coded bit stream length must be even.');
    end

    [nextState, outBits] = build80211BCCTrellis();
    numStates = 64;
    infMetric = 1e9;
    metric = infMetric * ones(numStates, 1);
    metric(1) = 0;

    for step = 1:(numel(rxBits) / 2)
        r0 = rxBits(2*step - 1);
        r1 = rxBits(2*step);
        newMetric = infMetric * ones(numStates, 1);

        for s = 0:numStates-1
            if metric(s+1) >= infMetric / 2
                continue;
            end

            for u = 0:1
                ns = double(nextState(s+1, u+1));
                e0 = outBits(s+1, u+1, 1);
                e1 = outBits(s+1, u+1, 2);
                branchMetric = (e0 ~= r0) + (e1 ~= r1);
                candidateMetric = metric(s+1) + branchMetric;

                if candidateMetric < newMetric(ns+1)
                    newMetric(ns+1) = candidateMetric;
                end
            end
        end

        metric = newMetric;
    end

    metricOut = metric(1);
end

function metricOut = bccBlockPathMetric(rxBits, rate, startState)
    if rate ~= 1/2
        error('Only rate-1/2 BCC is supported by this Fig.13 script.');
    end

    rxBits = rxBits(:);
    if mod(numel(rxBits), 2) ~= 0
        error('The coded bit block length must be even.');
    end

    [nextState, outBits] = build80211BCCTrellis();
    numStates = 64;
    metric = inf(numStates, 1);
    metric(startState + 1) = 0;

    for step = 1:(numel(rxBits) / 2)
        r0 = rxBits(2*step - 1);
        r1 = rxBits(2*step);
        newMetric = inf(numStates, 1);

        for s = 0:numStates-1
            for u = 0:1
                ns = double(nextState(s+1, u+1));
                e0 = outBits(s+1, u+1, 1);
                e1 = outBits(s+1, u+1, 2);
                branchMetric = (e0 ~= r0) + (e1 ~= r1);
                candidateMetric = metric(s+1) + branchMetric;

                if candidateMetric < newMetric(ns+1)
                    newMetric(ns+1) = candidateMetric;
                end
            end
        end

        metric = newMetric;
    end

    metricOut = min(metric);
end

function decoded = bccViterbiDecodeZeroTerminated(rxBits, rate)
    if rate ~= 1/2
        error('Only rate-1/2 BCC is supported by this Fig.13 script.');
    end

    rxBits = rxBits(:);
    [nextState, outBits] = build80211BCCTrellis();
    numStates = 64;
    numSteps = numel(rxBits) / 2;
    infMetric = 1e9;

    metric = infMetric * ones(numStates, 1);
    metric(1) = 0;
    prevState = zeros(numSteps, numStates);
    prevInput = zeros(numSteps, numStates);

    for step = 1:numSteps
        r0 = rxBits(2*step - 1);
        r1 = rxBits(2*step);
        newMetric = infMetric * ones(numStates, 1);
        newPrevState = zeros(1, numStates);
        newPrevInput = zeros(1, numStates);

        for s = 0:numStates-1
            if metric(s+1) >= infMetric / 2
                continue;
            end

            for u = 0:1
                ns = double(nextState(s+1, u+1));
                e0 = outBits(s+1, u+1, 1);
                e1 = outBits(s+1, u+1, 2);
                branchMetric = (e0 ~= r0) + (e1 ~= r1);
                candidateMetric = metric(s+1) + branchMetric;

                if candidateMetric < newMetric(ns+1)
                    newMetric(ns+1) = candidateMetric;
                    newPrevState(ns+1) = s;
                    newPrevInput(ns+1) = u;
                end
            end
        end

        metric = newMetric;
        prevState(step, :) = newPrevState;
        prevInput(step, :) = newPrevInput;
    end

    state = 0;
    decoded = zeros(numSteps, 1);

    for step = numSteps:-1:1
        decoded(step) = prevInput(step, state + 1);
        state = prevState(step, state + 1);
    end
end

function state = stateBeforeInputStep(bits, stepIndex)
    state = 0;
    for i = 1:(stepIndex - 1)
        u = bits(i);
        state = bitand(bitshift(u, 5) + bitshift(state, -1), 63);
    end
end

function [nextState, outBits] = build80211BCCTrellis()
    numStates = 64;
    nextState = zeros(numStates, 2, 'uint8');
    outBits = zeros(numStates, 2, 2, 'uint8');

    for s = 0:numStates-1
        d1 = bitand(s, 1);
        d2 = bitand(bitshift(s, -1), 1);
        d4 = bitand(bitshift(s, -3), 1);
        d5 = bitand(bitshift(s, -4), 1);
        d6 = bitand(bitshift(s, -5), 1);

        for u = 0:1
            nextState(s+1, u+1) = bitand(bitshift(u, 5) + bitshift(s, -1), 63);
            outBits(s+1, u+1, 1) = mod(u + d1 + d2 + d4 + d5, 2);
            outBits(s+1, u+1, 2) = mod(u + d1 + d4 + d5 + d6, 2);
        end
    end
end

function summary = summarizeResults(snrList, true0Hyp0Metric, true0Hyp1Metric, ...
        true1Hyp0Metric, true1Hyp1Metric, true0Margin, true1Margin, ...
        packetDetectFail)
    summary = repmat(struct( ...
        'SNR', [], ...
        'true0Hyp0Mean', [], 'true0Hyp0Std', [], ...
        'true0Hyp1Mean', [], 'true0Hyp1Std', [], ...
        'true1Hyp0Mean', [], 'true1Hyp0Std', [], ...
        'true1Hyp1Mean', [], 'true1Hyp1Std', [], ...
        'true0MarginMean', [], 'true0MarginStd', [], ...
        'true1MarginMean', [], 'true1MarginStd', [], ...
        'true0CorrectProbability', [], ...
        'true1CorrectProbability', [], ...
        'overallCorrectProbability', [], ...
        'tag0Mean', [], 'tag0Std', [], ...
        'tag1Mean', [], 'tag1Std', [], ...
        'noiseMean', [], 'noiseStd', [], ...
        'illegalMean', [], 'illegalStd', [], ...
        'marginMean', [], 'marginStd', [], ...
        'separationProbability', [], ...
        'packetDetectFailRate', [], ...
        'noiseDetectFailRate', [], 'illegalDetectFailRate', []), numel(snrList), 1);

    for i = 1:numel(snrList)
        t00 = true0Hyp0Metric(:, i);
        t01 = true0Hyp1Metric(:, i);
        t10 = true1Hyp0Metric(:, i);
        t11 = true1Hyp1Metric(:, i);
        m0 = true0Margin(:, i);
        m1 = true1Margin(:, i);
        valid0 = ~isnan(t00) & ~isnan(t01);
        valid1 = ~isnan(t10) & ~isnan(t11);
        validPair = valid0 & valid1;

        summary(i).SNR = snrList(i);
        summary(i).true0Hyp0Mean = mean(t00, 'omitnan');
        summary(i).true0Hyp0Std = std(t00, 'omitnan');
        summary(i).true0Hyp1Mean = mean(t01, 'omitnan');
        summary(i).true0Hyp1Std = std(t01, 'omitnan');
        summary(i).true1Hyp0Mean = mean(t10, 'omitnan');
        summary(i).true1Hyp0Std = std(t10, 'omitnan');
        summary(i).true1Hyp1Mean = mean(t11, 'omitnan');
        summary(i).true1Hyp1Std = std(t11, 'omitnan');
        summary(i).true0MarginMean = mean(m0, 'omitnan');
        summary(i).true0MarginStd = std(m0, 'omitnan');
        summary(i).true1MarginMean = mean(m1, 'omitnan');
        summary(i).true1MarginStd = std(m1, 'omitnan');
        summary(i).true0CorrectProbability = mean(t00(valid0) < t01(valid0));
        summary(i).true1CorrectProbability = mean(t11(valid1) < t10(valid1));
        summary(i).overallCorrectProbability = mean([ ...
            t00(valid0) < t01(valid0); ...
            t11(valid1) < t10(valid1)]);

        summary(i).tag0Mean = summary(i).true0Hyp0Mean;
        summary(i).tag0Std = summary(i).true0Hyp0Std;
        summary(i).tag1Mean = summary(i).true1Hyp0Mean;
        summary(i).tag1Std = summary(i).true1Hyp0Std;
        summary(i).noiseMean = summary(i).true0Hyp0Mean;
        summary(i).noiseStd = summary(i).true0Hyp0Std;
        summary(i).illegalMean = summary(i).true1Hyp0Mean;
        summary(i).illegalStd = summary(i).true1Hyp0Std;
        summary(i).marginMean = mean(true1Hyp0Metric(validPair, i) - true0Hyp0Metric(validPair, i), 'omitnan');
        summary(i).marginStd = std(true1Hyp0Metric(validPair, i) - true0Hyp0Metric(validPair, i), 'omitnan');
        summary(i).separationProbability = mean(true1Hyp0Metric(validPair, i) > true0Hyp0Metric(validPair, i));
        summary(i).packetDetectFailRate = mean(packetDetectFail(:, i));
        summary(i).noiseDetectFailRate = summary(i).packetDetectFailRate;
        summary(i).illegalDetectFailRate = summary(i).packetDetectFailRate;
    end
end

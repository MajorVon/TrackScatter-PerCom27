function results = run_fig10(varargin)
% =========================================================================
% Default configuration (override via Name-Value arguments)
% =========================================================================
default_numTrials    = 10000;
default_tagLen       = 16;
default_startSymInd  = 8;
default_PSDULength   = 150;
default_scrambler    = 93;
default_seed         = 20260601;
default_traceback    = Inf;
default_saveMat      = true;
% =========================================================================

    opts = localParseOptions(varargin, default_numTrials, default_tagLen, ...
        default_startSymInd, default_PSDULength, default_scrambler, ...
        default_traceback, default_seed, default_saveMat);
    rng(opts.seed, 'twister');

    scriptDir = fileparts(mfilename('fullpath'));
    outDir = fullfile(scriptDir, 'results');
    if ~exist(outDir, 'dir')
        mkdir(outDir);
    end
    srcDir = fullfile(fileparts(scriptDir), 'src');
    addpath(srcDir);

    cfg = BackscatterSimConfig();
    cfg.SNR = Inf;
    cfg.PSDULength = opts.PSDULength;
    cfg.MSDULength = cfg.PSDULength - 28;
    cfg.scramblerInitialization = opts.scramblerInitialization;

    setup = simPrepare(cfg);

    fprintf('=========================================================================\n');
    fprintf('  [Fig10 Three-Stage Hamming Distance PMF Simulation] Trials=%d | TagLen=%d | PSDU=%dB | Seed=%d\n', ...
        opts.numTrials, opts.tagLen, opts.PSDULength, opts.seed);
    fprintf('=========================================================================\n');
    rate = setup.mcsTable.Rate;
    nDbps = setup.mcsTable.NDBPS;
    nCbps = setup.mcsTable.NCBPS;
    psduBits = 8 * cfg.PSDULength;
    dataBitsPerPacket = setup.numSymbols * nDbps;
    codedBitsPerPacket = setup.numSymbols * nCbps;
    tracebackDepth = min(opts.tracebackDepth, dataBitsPerPacket);

    localValidateCoverage(opts, setup, psduBits, dataBitsPerPacket);

    tagBits = zeros(opts.numTrials, opts.tagLen, 'int8');
    hammingCoded52 = zeros(opts.numTrials, opts.tagLen);
    hammingPsdu26 = zeros(opts.numTrials, opts.tagLen);
    hammingLegal52 = zeros(opts.numTrials, opts.tagLen);
    hammingDrb52 = zeros(opts.numTrials, opts.tagLen);

    for trial = 1:opts.numTrials
        envPsdu = int8(randi([0 1], psduBits, 1));
        envData = localBuildDataBits(envPsdu, dataBitsPerPacket, opts.scramblerInitialization);
        envCoded = localBccEncode(envData, rate, codedBitsPerPacket);

        trialTagBits = int8(randi([0 1], opts.tagLen, 1));
        tagBits(trial, :) = trialTagBits.';
        tagMask = localTagMask(trialTagBits, opts.startSymbolInd, nCbps, codedBitsPerPacket);
        backscatterCoded = xor(envCoded, tagMask);

        envDecodedPsdu = localDecodeToPsdu(envCoded, rate, dataBitsPerPacket, ...
            psduBits, tracebackDepth);
        backscatterDecodedPsdu = localDecodeToPsdu(backscatterCoded, rate, ...
            dataBitsPerPacket, psduBits, tracebackDepth);

        envLegalSequence = localMinimumDistanceLegalSequence(envDecodedPsdu, dataBitsPerPacket, ...
            codedBitsPerPacket, rate, opts.scramblerInitialization);
        backscatterLegalSequence = localMinimumDistanceLegalSequence(backscatterDecodedPsdu, ...
            dataBitsPerPacket, codedBitsPerPacket, rate, opts.scramblerInitialization);

        for k = 1:opts.tagLen
            codedIdx = localCodedIndex(opts.startSymbolInd, k, nCbps);
            psduIdx = localPsduIndex(opts.startSymbolInd, k, nDbps);

            hammingCoded52(trial, k) = nnz(xor( ...
                envCoded(codedIdx), backscatterCoded(codedIdx)));
            hammingPsdu26(trial, k) = nnz(xor( ...
                envDecodedPsdu(psduIdx), backscatterDecodedPsdu(psduIdx)));
            hammingLegal52(trial, k) = nnz(xor( ...
                envLegalSequence(codedIdx), backscatterLegalSequence(codedIdx)));
            hammingDrb52(trial, k) = nnz(xor( ...
                backscatterLegalSequence(codedIdx), backscatterCoded(codedIdx)));
        end
    end

    summary = localSummarize(tagBits, hammingCoded52, hammingPsdu26, ...
        hammingLegal52, hammingDrb52, opts, setup);

    results = struct();
    results.opts = opts;
    results.cfg = cfg;
    results.setupSummary = localSetupSummary(setup);
    results.tagBits = tagBits;
    results.hammingCoded52 = hammingCoded52;
    results.hammingPsdu26 = hammingPsdu26;
    results.hammingLegal52 = hammingLegal52;
    results.hammingDrb52 = hammingDrb52;
    results.summary = summary;

    if opts.saveMat
        matPath = fullfile(outDir, opts.outputMat);
        save(matPath, 'results', 'opts', 'summary', 'tagBits', ...
            'hammingCoded52', 'hammingPsdu26', 'hammingLegal52', ...
            'hammingDrb52');
        fprintf('Saved MAT: %s\n', matPath);
    end

    localWritePmfCsv(fullfile(outDir, 'figure10a_pmf.csv'), tagBits, hammingCoded52, 52);
    localWritePmfCsv(fullfile(outDir, 'figure10b_pmf.csv'), tagBits, hammingLegal52, 52);
    localWritePmfCsv(fullfile(outDir, 'figure10c_pmf.csv'), tagBits, hammingPsdu26, 26);

    localPrintSummary(summary, opts);
end

function opts = localParseOptions(args, defTrials, defTagLen, defStartSym, defPSDULen, defScrambler, defTraceback, defSeed, defSaveMat)
    opts = struct();
    opts.numTrials = defTrials;
    opts.tagLen = defTagLen;
    opts.startSymbolInd = defStartSym;
    opts.PSDULength = defPSDULen;
    opts.scramblerInitialization = defScrambler;
    opts.tracebackDepth = defTraceback;
    opts.seed = defSeed;
    opts.saveMat = defSaveMat;
    opts.outputMat = 'figure10_three_stage_pmf_results.mat';

    if mod(numel(args), 2) ~= 0
        error('run_fig10:badArgs', ...
            'Name-value arguments must be paired.');
    end

    for i = 1:2:numel(args)
        name = char(args{i});
        if ~isfield(opts, name)
            error('run_fig10:unknownOption', ...
                'Unknown option "%s".', name);
        end
        opts.(name) = args{i + 1};
    end
end

function localValidateCoverage(opts, setup, psduBits, dataBitsPerPacket)
    nDbps = setup.mcsTable.NDBPS;
    nCbps = setup.mcsTable.NCBPS;
    firstDataBit = opts.startSymbolInd * nDbps + 1;
    lastDataBit = (opts.startSymbolInd + opts.tagLen) * nDbps;
    firstPsduBit = firstDataBit - 16;
    lastPsduBit = lastDataBit - 16;
    lastCodedBit = (opts.startSymbolInd + opts.tagLen) * nCbps;

    if firstPsduBit < 1
        error('run_fig10:coverageHitsService', ...
            'Tag coverage starts before PSDU bit 1. Increase startSymbolInd.');
    end

    if lastPsduBit > psduBits
        error('run_fig10:coverageExceedsPsdu', ...
            'Tag coverage needs PSDU bit %d, but PSDULength only provides %d bits.', ...
            lastPsduBit, psduBits);
    end

    if lastDataBit > dataBitsPerPacket || lastCodedBit > setup.numSymbols * nCbps
        error('run_fig10:coverageExceedsPacket', ...
            'Tag coverage exceeds packet DATA symbols.');
    end
end

function dataBits = localBuildDataBits(psduBits, totalLen, scramblerInitialization)
    serviceBits = zeros(16, 1, 'int8');
    tailBits = zeros(6, 1, 'int8');
    payloadForScrambler = [serviceBits; int8(psduBits(:))];
    scrambledPayload = int8(wlanScramble(double(payloadForScrambler), ...
        scramblerInitialization) ~= 0);
    dataBits = [scrambledPayload; tailBits];

    if numel(dataBits) > totalLen
        error('run_fig10:packetTooLong', ...
            'DATA bits %d exceed packet capacity %d.', numel(dataBits), totalLen);
    end

    dataBits = [dataBits; zeros(totalLen - numel(dataBits), 1, 'int8')];
end

function coded = localBccEncode(dataBits, rate, codedLen)
    coded = wlanBCCEncode(double(dataBits(:)), rate);
    coded = int8(coded(:) ~= 0);

    if numel(coded) < codedLen
        error('run_fig10:shortEncode', ...
            'Encoded length %d is shorter than expected length %d.', ...
            numel(coded), codedLen);
    end

    coded = coded(1:codedLen);
end

function psduBits = localDecodeToPsdu(codedBits, rate, dataLen, psduBitsNeeded, tracebackDepth)
    decodedData = wlanBCCDecode(double(codedBits(:)), rate, 'hard', tracebackDepth);
    decodedData = int8(decodedData(:) ~= 0);

    if numel(decodedData) < dataLen
        error('run_fig10:shortDecode', ...
            'Decoded length %d is shorter than expected length %d.', ...
            numel(decodedData), dataLen);
    end

    decodedData = decodedData(1:dataLen);
    descrambleLen = 16 + psduBitsNeeded;
    if numel(decodedData) < descrambleLen
        error('run_fig10:shortDescrambleInput', ...
            'Decoded DATA bits are shorter than SERVICE+PSDU length.');
    end

    scramInit = wlan.internal.scramblerInitialState(decodedData(1:7));
    if all(scramInit == 0)
        descrambled = decodedData(1:descrambleLen);
    else
        descrambled = int8(wlanScramble(double(decodedData(1:descrambleLen)), ...
            scramInit) ~= 0);
    end

    psduBits = descrambled(17:end);
end

function legalSequence = localMinimumDistanceLegalSequence(psduBits, dataLen, codedLen, rate, scramblerInitialization)
    dataBits = localBuildDataBits(psduBits, dataLen, scramblerInitialization);
    legalSequence = localBccEncode(dataBits, rate, codedLen);
end

function mask = localTagMask(tagBits, startSymbolInd, nCbps, codedLen)
    mask = false(codedLen, 1);
    for k = 1:numel(tagBits)
        if tagBits(k) == 0
            continue;
        end

        idx = localCodedIndex(startSymbolInd, k, nCbps);
        mask(idx) = true;
    end
end

function idx = localCodedIndex(startSymbolInd, tagOffset, nCbps)
    first = startSymbolInd * nCbps + (tagOffset - 1) * nCbps + 1;
    idx = first:(first + nCbps - 1);
end

function idx = localPsduIndex(startSymbolInd, tagOffset, nDbps)
    firstData = startSymbolInd * nDbps + (tagOffset - 1) * nDbps + 1;
    firstPsdu = firstData - 16;
    idx = firstPsdu:(firstPsdu + nDbps - 1);
end

function summary = localSummarize(tagBits, hammingCoded52, hammingPsdu26, ...
        hammingLegal52, hammingDrb52, opts, setup)

    tagVec = double(tagBits(:));
    summary = struct();
    summary.numTrials = opts.numTrials;
    summary.tagLen = opts.tagLen;
    summary.totalComparedCodewords = numel(tagVec);
    summary.nDbps = setup.mcsTable.NDBPS;
    summary.nCbps = setup.mcsTable.NCBPS;
    summary.startSymbolInd = opts.startSymbolInd;
    summary.coveredSymbolInd = opts.startSymbolInd + (0:opts.tagLen-1);
    summary.coded52 = localMetricSummary(hammingCoded52(:), tagVec);
    summary.psdu26 = localMetricSummary(hammingPsdu26(:), tagVec);
    summary.legal52 = localMetricSummary(hammingLegal52(:), tagVec);
    summary.drb52 = localMetricSummary(hammingDrb52(:), tagVec);
end

function metric = localMetricSummary(values, tagVec)
    metric = struct();
    metric.all = localVectorSummary(values);
    metric.tag0 = localVectorSummary(values(tagVec == 0));
    metric.tag1 = localVectorSummary(values(tagVec == 1));
    metric.uniqueValues = unique(values(:)).';
end

function s = localVectorSummary(values)
    values = double(values(:));
    if isempty(values)
        s = struct('n', 0, 'min', NaN, 'q1', NaN, 'median', NaN, ...
            'q3', NaN, 'max', NaN, 'mean', NaN);
        return;
    end

    s = struct( ...
        'n', numel(values), ...
        'min', min(values), ...
        'q1', prctile(values, 25), ...
        'median', median(values), ...
        'q3', prctile(values, 75), ...
        'max', max(values), ...
        'mean', mean(values));
end

function setupSummary = localSetupSummary(setup)
    setupSummary = struct();
    setupSummary.numSymbols = setup.numSymbols;
    setupSummary.NDBPS = setup.mcsTable.NDBPS;
    setupSummary.NCBPS = setup.mcsTable.NCBPS;
    setupSummary.rate = setup.mcsTable.Rate;
end

function localPrintSummary(summary, opts)
    fprintf('dual-packet hamming e2e: trials=%d tagLen=%d seed=%d\n', ...
        opts.numTrials, opts.tagLen, opts.seed);
    localPrintMetric('coded52 env-vs-backscatter', summary.coded52);
    localPrintMetric('psdu26 decoded/descrambled', summary.psdu26);
    localPrintMetric('legal52 min-distance-legal-sequence', summary.legal52);
    localPrintMetric('drb52 backscatter-legal-vs-backscatter', summary.drb52);
end

function localPrintMetric(name, metric)
    fprintf('%s: all mean=%.4f median=%.1f min=%g max=%g | tag0 mean=%.4f | tag1 mean=%.4f\n', ...
        name, metric.all.mean, metric.all.median, metric.all.min, metric.all.max, ...
        metric.tag0.mean, metric.tag1.mean);
end

function localWritePmfCsv(path, tagBits, distances, maxDistance)
    tagValues = double(tagBits(:));
    values = double(distances(:));
    edges = -0.5:1:(maxDistance + 0.5);
    count0 = histcounts(values(tagValues == 0), edges).';
    count1 = histcounts(values(tagValues == 1), edges).';
    probability0 = count0 / sum(count0);
    probability1 = count1 / sum(count1);
    data = table((0:maxDistance).', count0, count1, probability0, probability1, ...
        'VariableNames', {'hamming_distance','tagbit0_count','tagbit1_count', ...
        'tagbit0_probability','tagbit1_probability'});
    writetable(data, path);
    fprintf('Saved CSV: %s\n', path);
end

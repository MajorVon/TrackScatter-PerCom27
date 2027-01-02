function [summaryTbl, detailTbl, batchTbl, prepSummaryTbl, decompTbl] = benchmark_fig19_fair(tagLengths, numSamples, methods, options)
%BENCHMARK_FIG19_FAIR Tag-region and prefix-preparation decoding-latency benchmark for Fig. 19.
%
% Evaluates stateful BCC and tag-region decoding latency across 5 systems:
%   1. R2D: Stateful BCC prefix preparation over the 13-symbol prefix and
%      dual-path stateful BCC encoding + compareTagBlocks over n*26 tag bits.
%   2. FreeRider: Vectorized compareTagBlocks over N_tbps = 4 (104 payload bits/tag bit).
%   3. RapidRider: Prefix scrambler-seed recovery + 13-symbol state preparation
%      (T_prep) and tag-region stateful scramble + BCC + compareTagBlocks (T_tag).
%   4. PD: 64-state ACS LUT tag-region decoding (T_tag) with prefix prep separate.
%   5. TwoferScatter: Full-packet hard DFS candidate enumeration + pattern repair
%      + MAC CRC-32 early-stop decoding latency across tag lengths 2..8.

scriptDir = fileparts(mfilename('fullpath'));
fig19Dir = fileparts(scriptDir);
adaptedDir = fullfile(fig19Dir, 'source', 'scripts');
resultDir = fullfile(fig19Dir, 'results', 'timing_fair');
if ~isfolder(resultDir)
    mkdir(resultDir);
end

if nargin < 1 || isempty(tagLengths)
    tagLengths = 2:8;
end
if nargin < 2 || isempty(numSamples)
    numSamples = 8;
end
if nargin < 3 || isempty(methods)
    methods = ["R2D", "PD", "RapidRider", "FreeRider"];
else
    methods = string(methods(:).');
end
if nargin < 4 || isempty(options)
    options = struct();
end

canonicalMethods = ["R2D", "PD", "RapidRider", "FreeRider", "TwoferScatter"];
for k = 1:numel(methods)
    if ~any(canonicalMethods == methods(k))
        error('Fig19Fair:UnknownMethod', 'Unknown method "%s".', methods(k));
    end
end

if ~isfield(options, 'preserveTwofer')
    options.preserveTwofer = ~any(methods == "TwoferScatter");
end
if ~isfield(options, 'preserveTwoferFrom')
    options.preserveTwoferFrom = fullfile(fig19Dir, 'results', 'timing_stable_prefix_previous');
end
if ~isfield(options, 'inputsFile')
    options.inputsFile = fullfile(fig19Dir, 'results', 'timing_direct', 'fig19_direct_inputs.mat');
end
if ~isfield(options, 'numBatches')
    options.numBatches = 8;
end
if ~isfield(options, 'batchSeed')
    options.batchSeed = 20261121;
end
if ~isfield(options, 'measurePrep')
    options.measurePrep = true;
end
if ~isfield(options, 'saveResults')
    options.saveResults = isequal(sort(tagLengths(:).'), 2:8) && numSamples == 8 && options.numBatches == 8;
end

if any(methods == "RapidRider") && ~options.measurePrep
    error('Fig19Fair:PrepRequiredForRapidRider', ...
        'options.measurePrep must be true when RapidRider is benchmarked.');
end

addpath(scriptDir);
addpath(adaptedDir);

rngSeed = 20261120;
psduBytesTarget = 254;
snrDb = 30;
startSymbolInd = 13;
numCBPS = 52;
numDBPS = 26;

nTbpsMap = struct('R2D', 1, 'PD', 1, 'RapidRider', 1, ...
    'FreeRider', 4, 'TwoferScatter', 2);
tagRepMap = struct('R2D', 2000, 'PD', 100, 'RapidRider', 600, 'FreeRider', 2000);
prepRepMap = struct('R2D', 1500, 'PD', 40, 'RapidRider', 200, 'FreeRider', 2000, 'TwoferScatter', 2000);
fastWarmupsPerBatch = 2;
numBatches = options.numBatches;

% 1. Load persisted shared inputs (never invoke wlanWaveformGenerator)
[inputsByLen, actualPsduBytes] = loadPersistedInputs( ...
    options.inputsFile, rngSeed, psduBytesTarget, snrDb, startSymbolInd, numSamples);

% 2. Bit-exact & numerical equivalence verification before any timing
verifyFairEquivalence(actualPsduBytes, startSymbolInd, numCBPS, numDBPS);

% 3. Initialize static/one-time objects and global warmup outside timers
crcDet = comm.CRCDetector( ...
    [32 26 23 22 16 12 11 10 8 7 5 4 2 1 0], ...
    'InitialConditions', 1, 'DirectMethod', true, 'FinalXOR', 1);
probeSd = inputsByLen{1}{1};
for w = 1:5
    r2dPrepW = r2dPreparePrefix(probeSd.rxPSDU1, probeSd.mpdu, startSymbolInd, numCBPS);
    r2dTagRegionKernel(probeSd.rxPSDU1, probeSd.mpdu, r2dPrepW.rxInitState, r2dPrepW.refInitState, 2, startSymbolInd, numCBPS);

    pmW = pd_prepare_prefix(probeSd.hardBits1, startSymbolInd, numCBPS);
    pd_tag_region_decode(probeSd.hardBits1, pmW, 2, 1, startSymbolInd, numCBPS);

    rrW = rapidRiderPreparePrefix(probeSd.hardBits1, probeSd.mpdu, startSymbolInd, numCBPS);
    rapidRiderTagRegionKernel(probeSd.hardBits1, probeSd.mpdu, rrW.scramState, rrW.bccState, 2, startSymbolInd, numCBPS);

    frW = freeRiderPrepare(probeSd.rxPSDU4, probeSd.mpdu, startSymbolInd, nTbpsMap.FreeRider, numDBPS);
    freeRiderTagRegionKernel(frW.rxBits, frW.refBits, frW.baseOff, 2, frW.blockLen);

    twoferPrepare(probeSd.rxPSDU2, crcDet);
end
if any(methods == "TwoferScatter")
    twoferV0HardDecode(probeSd.rxPSDU2, 2, nTbpsMap.TwoferScatter, crcDet);
end

kernelFiles = { ...
    fullfile(scriptDir, 'benchmark_fig19_fair.m'), ...
    fullfile(scriptDir, 'compareTagBlocks.m'), ...
    fullfile(scriptDir, 'pd_acs_lut.m'), ...
    fullfile(scriptDir, 'pd_prepare_prefix.m'), ...
    fullfile(scriptDir, 'pd_tag_region_decode.m'), ...
    fullfile(scriptDir, 'pd_greedy_decode.m'), ...
    fullfile(adaptedDir, 'bcc80211_encode_rate_half.m'), ...
    fullfile(adaptedDir, 'bcc80211_encode_rate_half_native.m'), ...
    fullfile(adaptedDir, 'bcc80211_encode_rate_half_stateful.m'), ...
    fullfile(adaptedDir, 'recover_rapidrider_scrambler_seed.m'), ...
    fullfile(adaptedDir, 'build_rapidrider_reference_psdu.m'), ...
    fullfile(adaptedDir, 'rapidrider_block_decode.m'), ...
    fullfile(adaptedDir, 'twoferV0HardDecode.m')};
kernelHashes = computeFileHashes(kernelFiles);

fastMethods = methods(methods ~= "TwoferScatter");
runTwofer = any(methods == "TwoferScatter");

fprintf('FIG19_FAIR_START tagLengths=[%s] numSamples=%d methods=[%s] batches=%d PSDU=%dB SNR=%ddB\n', ...
    num2str(tagLengths), numSamples, strjoin(methods, ','), numBatches, actualPsduBytes, snrDb);

% 4. Measure one-time static costs separately
oneTimeCosts = measureOneTimeCosts();

% 5. Measure per-packet preparation overhead (T_init / T_prep) separately
prepSummaryTbl = table();
prepDetailTbl = table();
prepBatchTbl = table();
prepBatchSummaryTbl = table();
prepSampleMatrix = nan(numel(tagLengths), numel(canonicalMethods), numSamples);
if options.measurePrep
    [prepSummaryTbl, prepDetailTbl, prepBatchTbl, prepBatchSummaryTbl, prepSampleMatrix] = benchmarkFixedPrep( ...
        inputsByLen, tagLengths, numSamples, canonicalMethods, prepRepMap, ...
        fastWarmupsPerBatch, numBatches, options.batchSeed + 1000, ...
        startSymbolInd, numCBPS, numDBPS, nTbpsMap, actualPsduBytes, snrDb, rngSeed, crcDet);
end

% 6. Precompute per-packet prefix states outside T_tag timer
numLens = numel(tagLengths);
preppedInputs = cell(numLens, numSamples);
for li = 1:numLens
    tagLen = tagLengths(li);
    for si = 1:numSamples
        sd = inputsByLen{tagLen - 1}{si};
        p = struct();
        p.r2dPrep = r2dPreparePrefix(sd.rxPSDU1, sd.mpdu, startSymbolInd, numCBPS);
        p.pdPrefixMetric = pd_prepare_prefix(sd.hardBits1, startSymbolInd, numCBPS);
        p.rrPrep = rapidRiderPreparePrefix(sd.hardBits1, sd.mpdu, startSymbolInd, numCBPS);
        p.frPrep = freeRiderPrepare(sd.rxPSDU4, sd.mpdu, startSymbolInd, nTbpsMap.FreeRider, numDBPS);
        preppedInputs{li, si} = p;
    end
end

% 7. Measure tag-region decoding time (T_tag) with multi-batch interleaving
numFast = numel(fastMethods);
fastBatchTimes = nan(numLens, numFast, numSamples, numBatches);
fastDecoded = strings(numLens, numFast, numSamples);
fastCorrect = false(numLens, numFast, numSamples);
fastOk = false(numLens, numFast, numSamples);
fastStatus = repmat("not_run", numLens, numFast, numSamples);
batchRows = cell(0, 1);

if numFast > 0
    [lenGrid, mGrid, sGrid] = ndgrid(1:numLens, 1:numFast, 1:numSamples);
    jobList = [lenGrid(:), mGrid(:), sGrid(:)];
    numJobs = size(jobList, 1);

    for b = 1:numBatches
        bs = RandStream('mt19937ar', 'Seed', options.batchSeed + b);
        order = randperm(bs, numJobs);
        for jIdx = 1:numJobs
            job = jobList(order(jIdx), :);
            li = job(1);
            mi = job(2);
            si = job(3);

            tagLen = tagLengths(li);
            mName = char(fastMethods(mi));
            sd = inputsByLen{tagLen - 1}{si};
            p = preppedInputs{li, si};
            reps = tagRepMap.(mName);

            try
                switch mName
                    case 'R2D'
                        fn = @() r2dTagRegionKernel(sd.rxPSDU1, sd.mpdu, p.r2dPrep.rxInitState, p.r2dPrep.refInitState, tagLen, startSymbolInd, numCBPS);
                    case 'PD'
                        fn = @() pd_tag_region_decode(sd.hardBits1, p.pdPrefixMetric, tagLen, 1, startSymbolInd, numCBPS);
                    case 'RapidRider'
                        fn = @() rapidRiderTagRegionKernel(sd.hardBits1, sd.mpdu, p.rrPrep.scramState, p.rrPrep.bccState, tagLen, startSymbolInd, numCBPS);
                    case 'FreeRider'
                        fn = @() freeRiderTagRegionKernel(p.frPrep.rxBits, p.frPrep.refBits, p.frPrep.baseOff, tagLen, p.frPrep.blockLen);
                end

                [elapsedS, tagHat] = timeKernel(fn, reps, fastWarmupsPerBatch);
                decodedStr = string(char(int8(tagHat(:)).' + '0'));
                isCorrect = isequal(int8(tagHat(:)), sd.tagData(:));

                fastBatchTimes(li, mi, si, b) = elapsedS;
                fastDecoded(li, mi, si) = decodedStr;
                fastCorrect(li, mi, si) = isCorrect;
                fastOk(li, mi, si) = true;
                fastStatus(li, mi, si) = "ok";

                batchRows{end+1, 1} = struct( ...
                    'method', string(mName), ...
                    'tag_bits', tagLen, ...
                    'sample_index', si, ...
                    'batch_index', b, ...
                    'execution_order', jIdx, ...
                    'repetitions', reps, ...
                    'warmup_calls', fastWarmupsPerBatch, ...
                    'batch_time_s', elapsedS, ...
                    'decode_correct', double(isCorrect), ...
                    'status', "ok"); %#ok<AGROW>
            catch ME
                fastStatus(li, mi, si) = "error:" + string(ME.identifier);
                batchRows{end+1, 1} = struct( ...
                    'method', string(mName), ...
                    'tag_bits', tagLen, ...
                    'sample_index', si, ...
                    'batch_index', b, ...
                    'execution_order', jIdx, ...
                    'repetitions', reps, ...
                    'warmup_calls', fastWarmupsPerBatch, ...
                    'batch_time_s', NaN, ...
                    'decode_correct', 0, ...
                    'status', fastStatus(li, mi, si)); %#ok<AGROW>
                warning('Method %s L=%d sample=%d batch=%d failed: %s', mName, tagLen, si, b, ME.message);
            end
        end
        fprintf('  Completed T_tag batch %d/%d (%d jobs, interleaved)\n', b, numBatches, numJobs);
    end
end

% 8. TwoferScatter baseline evaluation
twoferDetailRows = cell(0, 1);
twoferSummaryRows = cell(0, 1);
if runTwofer
    for li = 1:numLens
        tagLen = tagLengths(li);
        reps = selectTwoferReps(tagLen);
        warmups = double(tagLen <= 5);
        nTbps = nTbpsMap.TwoferScatter;

        sampleTimes = nan(numSamples, 1);
        sampleCorrect = false(numSamples, 1);
        sampleCrcPass = nan(numSamples, 1);
        sampleCrcChecks = nan(numSamples, 1);
        sampleOkStatus = false(numSamples, 1);
        twoferIdx = find(canonicalMethods == "TwoferScatter", 1);

        for si = 1:numSamples
            sd = inputsByLen{tagLen - 1}{si};
            tagTruthStr = string(char(sd.tagData.' + '0'));
            decodedStr = "";
            crcPass = NaN;
            crcChecks = NaN;
            elapsedS = NaN;
            rowStatus = "ok";

            try
                for w = 1:warmups
                    twoferV0HardDecode(sd.rxPSDU2, tagLen, nTbps, crcDet);
                end
                t0 = tic;
                for r = 1:reps
                    [crcFlag, tagHat, tInfo] = twoferV0HardDecode(sd.rxPSDU2, tagLen, nTbps, crcDet);
                end
                elapsedS = toc(t0) / reps;
                crcPass = double(crcFlag);
                crcChecks = tInfo.crcChecks;
                decodedStr = string(char(int8(tagHat(:)).' + '0'));
                isCorrect = isequal(int8(tagHat(:)), sd.tagData(:)) && logical(crcPass);

                sampleTimes(si) = elapsedS;
                sampleCorrect(si) = isCorrect;
                sampleCrcPass(si) = crcPass;
                sampleCrcChecks(si) = crcChecks;
                sampleOkStatus(si) = true;
            catch ME
                rowStatus = "error:" + string(ME.identifier);
                warning('Method TwoferScatter L=%d sample=%d failed: %s', tagLen, si, ME.message);
            end

            prepS = prepSampleMatrix(li, twoferIdx, si);
            twoferDetailRows{end+1, 1} = struct( ...
                'method', "TwoferScatter", ...
                'tag_bits', tagLen, ...
                'sample_index', si, ...
                'tag_truth', tagTruthStr, ...
                'tag_decoded', decodedStr, ...
                'decode_correct', double(sampleCorrect(si)), ...
                'crc_pass', double(crcPass), ...
                'crc_checks', crcChecks, ...
                'repetitions', reps, ...
                'warmup_calls', warmups, ...
                'decode_time_s', elapsedS, ...
                'raw_tag_time_s', elapsedS, ...
                'prep_time_s', prepS, ...
                'allocation_symbols', NaN, ...
                'prep_per_symbol_s', NaN, ...
                'allocated_prep_time_s', 0, ...
                'final_time_s', elapsedS, ...
                'n_tbps', nTbps, ...
                'psdu_bytes', actualPsduBytes, ...
                'snr_db', snrDb, ...
                'scrambler_seed', sd.scramSeed, ...
                'status', rowStatus); %#ok<AGROW>
        end

        validTimes = sampleTimes(sampleOkStatus & ~isnan(sampleTimes));
        completed = numel(validTimes);
        failed = numSamples - completed;
        sumStatus = resolveSummaryStatus(completed, numSamples);
        [ifaceDesc, refReq, scopeDesc] = methodFairMetadata('TwoferScatter');
        prepMean = mean(squeeze(prepSampleMatrix(li, twoferIdx, :)), 'omitnan');
        meanTime = mean(validTimes, 'omitnan');
        twoferSummaryRows{end+1, 1} = struct( ...
            'method', "TwoferScatter", ...
            'tag_bits', tagLen, ...
            'decode_time_s', meanTime, ...
            'std_time_s', std(validTimes, 0, 'omitnan'), ...
            'median_time_s', median(validTimes, 'omitnan'), ...
            'min_time_s', min(validTimes, [], 'omitnan'), ...
            'max_time_s', max(validTimes, [], 'omitnan'), ...
            'raw_tag_time_s', meanTime, ...
            'prep_time_s', prepMean, ...
            'allocation_symbols', NaN, ...
            'prep_per_symbol_s', NaN, ...
            'allocated_prep_time_s', 0, ...
            'final_time_s', meanTime, ...
            'success_rate', mean(double(sampleCorrect(sampleOkStatus)), 'omitnan'), ...
            'crc_pass_rate', mean(double(sampleCrcPass(sampleOkStatus)), 'omitnan'), ...
            'mean_crc_checks', mean(sampleCrcChecks(sampleOkStatus), 'omitnan'), ...
            'samples', numSamples, ...
            'completed_samples', completed, ...
            'failed_samples', failed, ...
            'status', sumStatus, ...
            'repetitions', reps, ...
            'warmup_calls', warmups, ...
            'n_tbps', nTbps, ...
            'psdu_bytes', actualPsduBytes, ...
            'snr_db', snrDb, ...
            'input_interface', string(ifaceDesc), ...
            'reference_required', refReq, ...
            'timing_scope', string(scopeDesc), ...
            'source', "Simulated 802.11n MCS0 254B PSDU (SNR=30dB, seed=" + string(rngSeed) + ")"); %#ok<AGROW>
    end
end

twoferPreserved = struct('used', false, 'envInfo', struct(), 'sourceDir', '', 'hashSha256', '');
preservedSummaryTbl = table();
preservedDetailTbl = table();
if ~runTwofer && options.preserveTwofer
    prevMat = fullfile(options.preserveTwoferFrom, 'fig19_direct_results.mat');
    if ~isfile(prevMat)
        error('Fig19Fair:MissingPreservedTwofer', 'Preserved TwoferScatter MAT not found: %s', prevMat);
    end
    prev = load(prevMat, 'summaryTbl', 'detailTbl', 'envInfo');
    preservedSummaryTbl = prev.summaryTbl(prev.summaryTbl.method == "TwoferScatter" & ismember(prev.summaryTbl.tag_bits, tagLengths), :);
    preservedDetailTbl = prev.detailTbl(prev.detailTbl.method == "TwoferScatter" & ismember(prev.detailTbl.tag_bits, tagLengths), :);

    % Cross-check against timing_prefix_previous as well
    origPrefixMat = fullfile(fig19Dir, 'results', 'timing_prefix_previous', 'fig19_direct_results.mat');
    if isfile(origPrefixMat)
        origPrev = load(origPrefixMat, 'summaryTbl', 'detailTbl');
        origSum = origPrev.summaryTbl(origPrev.summaryTbl.method == "TwoferScatter" & ismember(origPrev.summaryTbl.tag_bits, tagLengths), :);
        origDet = origPrev.detailTbl(origPrev.detailTbl.method == "TwoferScatter" & ismember(origPrev.detailTbl.tag_bits, tagLengths), :);
        assert(isequaln(preservedSummaryTbl.decode_time_s, origSum.decode_time_s), 'Preserved Twofer summary mismatch vs timing_prefix_previous.');
        assert(isequaln(preservedDetailTbl.decode_time_s, origDet.decode_time_s), 'Preserved Twofer detail mismatch vs timing_prefix_previous.');
    end

    prevTwoferHash = extractHash(prev.envInfo.kernelHashes, 'twoferV0HardDecode.m');
    currTwoferHash = extractHash(kernelHashes, 'twoferV0HardDecode.m');
    if ~strcmp(prevTwoferHash, currTwoferHash)
        fprintf(['  [Info] twoferV0HardDecode.m hash differs from archived baseline ' ...
            '(%s vs %s; e.g., line-ending/packaging normalization); carrying over preserved ' ...
            'TwoferScatter timing.\n'], ...
            currTwoferHash(1:min(12, end)), prevTwoferHash(1:min(12, end)));
    end

    % Attach timing breakdown columns for TwoferScatter
    twoferIdx = find(canonicalMethods == "TwoferScatter", 1);
    detPrep = nan(height(preservedDetailTbl), 1);
    for k = 1:height(preservedDetailTbl)
        liMatch = find(tagLengths == preservedDetailTbl.tag_bits(k), 1);
        siMatch = preservedDetailTbl.sample_index(k);
        if ~isempty(liMatch) && siMatch >= 1 && siMatch <= numSamples
            detPrep(k) = prepSampleMatrix(liMatch, twoferIdx, siMatch);
        end
    end
    preservedDetailTbl.raw_tag_time_s = preservedDetailTbl.decode_time_s;
    preservedDetailTbl.prep_time_s = detPrep;
    preservedDetailTbl.allocation_symbols = nan(height(preservedDetailTbl), 1);
    preservedDetailTbl.prep_per_symbol_s = nan(height(preservedDetailTbl), 1);
    preservedDetailTbl.allocated_prep_time_s = zeros(height(preservedDetailTbl), 1);
    preservedDetailTbl.final_time_s = preservedDetailTbl.decode_time_s;

    sumPrep = nan(height(preservedSummaryTbl), 1);
    for k = 1:height(preservedSummaryTbl)
        liMatch = find(tagLengths == preservedSummaryTbl.tag_bits(k), 1);
        if ~isempty(liMatch)
            sumPrep(k) = mean(squeeze(prepSampleMatrix(liMatch, twoferIdx, :)), 'omitnan');
        end
    end
    preservedSummaryTbl.raw_tag_time_s = preservedSummaryTbl.decode_time_s;
    preservedSummaryTbl.prep_time_s = sumPrep;
    preservedSummaryTbl.allocation_symbols = nan(height(preservedSummaryTbl), 1);
    preservedSummaryTbl.prep_per_symbol_s = nan(height(preservedSummaryTbl), 1);
    preservedSummaryTbl.allocated_prep_time_s = zeros(height(preservedSummaryTbl), 1);
    preservedSummaryTbl.final_time_s = preservedSummaryTbl.decode_time_s;

    twoferPreserved.used = true;
    twoferPreserved.envInfo = prev.envInfo;
    twoferPreserved.sourceDir = options.preserveTwoferFrom;
    twoferPreserved.hashSha256 = currTwoferHash;
    fprintf('  Loaded TwoferScatter baseline from %s (%d summary, %d detail rows, hash=%s)\n', ...
        options.preserveTwoferFrom, height(preservedSummaryTbl), height(preservedDetailTbl), currTwoferHash);
end

% 9. Assemble final tables (with RapidRider prep allocation N_service = n)
detailRows = cell(0, 1);
summaryRows = cell(0, 1);
batchSummaryRows = cell(0, 1);

for li = 1:numLens
    tagLen = tagLengths(li);
    for mi = 1:numFast
        mName = char(fastMethods(mi));
        mCanonIdx = find(canonicalMethods == string(mName), 1);
        repsPerBatch = tagRepMap.(mName);
        totalReps = repsPerBatch * numBatches;
        nTbps = nTbpsMap.(mName);

        sampleRawTagTimes = nan(numSamples, 1);
        samplePrepTimes = nan(numSamples, 1);
        samplePrepPerSym = nan(numSamples, 1);
        sampleAllocPrep = nan(numSamples, 1);
        sampleFinalTimes = nan(numSamples, 1);
        sampleBatchStds = nan(numSamples, 1);
        sampleBatchVars = nan(numSamples, 1);
        sampleCorrect = false(numSamples, 1);
        sampleOkStatus = false(numSamples, 1);

        if strcmp(mName, 'RapidRider')
            % Each packet in fig19_direct_inputs.mat decodes only n tag
            % symbols (N_tbps = 1), so N_service = n (allocation_symbols = n).
            allocSymbols = tagLen * nTbps;
        else
            allocSymbols = NaN;
        end

        for si = 1:numSamples
            sd = inputsByLen{tagLen - 1}{si};
            tagTruthStr = string(char(sd.tagData.' + '0'));
            bVec = squeeze(fastBatchTimes(li, mi, si, :));
            validB = bVec(~isnan(bVec));
            prepS = prepSampleMatrix(li, mCanonIdx, si);
            samplePrepTimes(si) = prepS;

            if numel(validB) == numBatches && fastOk(li, mi, si)
                rawTagS = mean(validB);
                sampleRawTagTimes(si) = rawTagS;
                sampleBatchStds(si) = std(validB, 0);
                sampleBatchVars(si) = var(validB, 0);
                sampleCorrect(si) = fastCorrect(li, mi, si);
                sampleOkStatus(si) = true;

                if strcmp(mName, 'RapidRider')
                    prepPerSymS = prepS / allocSymbols;
                    allocPrepS = (tagLen * nTbps / allocSymbols) * prepS;
                    finalS = rawTagS + allocPrepS;
                else
                    prepPerSymS = NaN;
                    allocPrepS = 0;
                    finalS = rawTagS;
                end
                samplePrepPerSym(si) = prepPerSymS;
                sampleAllocPrep(si) = allocPrepS;
                sampleFinalTimes(si) = finalS;
            end

            detailRows{end+1, 1} = struct( ...
                'method', string(mName), ...
                'tag_bits', tagLen, ...
                'sample_index', si, ...
                'tag_truth', tagTruthStr, ...
                'tag_decoded', fastDecoded(li, mi, si), ...
                'decode_correct', double(sampleCorrect(si)), ...
                'crc_pass', NaN, ...
                'crc_checks', NaN, ...
                'repetitions', totalReps, ...
                'warmup_calls', fastWarmupsPerBatch * numBatches, ...
                'decode_time_s', sampleFinalTimes(si), ...
                'raw_tag_time_s', sampleRawTagTimes(si), ...
                'prep_time_s', samplePrepTimes(si), ...
                'allocation_symbols', allocSymbols, ...
                'prep_per_symbol_s', samplePrepPerSym(si), ...
                'allocated_prep_time_s', sampleAllocPrep(si), ...
                'final_time_s', sampleFinalTimes(si), ...
                'n_tbps', nTbps, ...
                'psdu_bytes', actualPsduBytes, ...
                'snr_db', snrDb, ...
                'scrambler_seed', sd.scramSeed, ...
                'status', fastStatus(li, mi, si)); %#ok<AGROW>
        end

        validFinal = sampleFinalTimes(sampleOkStatus & ~isnan(sampleFinalTimes));
        validRawTag = sampleRawTagTimes(sampleOkStatus & ~isnan(sampleRawTagTimes));
        completed = numel(validFinal);
        failed = numSamples - completed;
        sumStatus = resolveSummaryStatus(completed, numSamples);
        [ifaceDesc, refReq, scopeDesc] = methodFairMetadata(mName);

        allBatchesFlat = reshape(fastBatchTimes(li, mi, :, :), [], 1);
        allBatchesFlat = allBatchesFlat(~isnan(allBatchesFlat));

        meanFinal = mean(validFinal, 'omitnan');
        meanRawTag = mean(validRawTag, 'omitnan');
        meanPrep = mean(samplePrepTimes(sampleOkStatus), 'omitnan');
        meanPrepPerSym = mean(samplePrepPerSym(sampleOkStatus), 'omitnan');
        meanAllocPrep = mean(sampleAllocPrep(sampleOkStatus), 'omitnan');

        if strcmp(mName, 'RapidRider')
            srcDesc = "Fair tag-region + N_service=n prep allocation (802.11n MCS0 254B, SNR=30dB, seed=" + ...
                string(rngSeed) + ", " + string(numBatches) + " interleaved batches)";
        else
            srcDesc = "Fair tag-region only, 802.11n MCS0 254B PSDU (SNR=30dB, seed=" + string(rngSeed) + ...
                ", " + string(numBatches) + " interleaved batches x " + string(repsPerBatch) + " reps)";
        end

        summaryRows{end+1, 1} = struct( ...
            'method', string(mName), ...
            'tag_bits', tagLen, ...
            'decode_time_s', meanFinal, ...
            'std_time_s', std(validFinal, 0, 'omitnan'), ...
            'median_time_s', median(validFinal, 'omitnan'), ...
            'min_time_s', min(validFinal, [], 'omitnan'), ...
            'max_time_s', max(validFinal, [], 'omitnan'), ...
            'raw_tag_time_s', meanRawTag, ...
            'prep_time_s', meanPrep, ...
            'allocation_symbols', allocSymbols, ...
            'prep_per_symbol_s', meanPrepPerSym, ...
            'allocated_prep_time_s', meanAllocPrep, ...
            'final_time_s', meanFinal, ...
            'success_rate', mean(double(sampleCorrect(sampleOkStatus)), 'omitnan'), ...
            'crc_pass_rate', NaN, ...
            'mean_crc_checks', NaN, ...
            'samples', numSamples, ...
            'completed_samples', completed, ...
            'failed_samples', failed, ...
            'status', sumStatus, ...
            'repetitions', totalReps, ...
            'warmup_calls', fastWarmupsPerBatch * numBatches, ...
            'n_tbps', nTbps, ...
            'psdu_bytes', actualPsduBytes, ...
            'snr_db', snrDb, ...
            'input_interface', string(ifaceDesc), ...
            'reference_required', refReq, ...
            'timing_scope', string(scopeDesc), ...
            'source', srcDesc); %#ok<AGROW>

        batchSummaryRows{end+1, 1} = struct( ...
            'method', string(mName), ...
            'tag_bits', tagLen, ...
            'num_batches', numBatches, ...
            'reps_per_batch', repsPerBatch, ...
            'mean_raw_tag_time_s', meanRawTag, ...
            'mean_final_time_s', meanFinal, ...
            'across_sample_std_s', std(validFinal, 0, 'omitnan'), ...
            'mean_within_sample_batch_std_s', mean(sampleBatchStds, 'omitnan'), ...
            'mean_within_sample_batch_var_s', mean(sampleBatchVars, 'omitnan'), ...
            'all_batches_std_s', std(allBatchesFlat, 0, 'omitnan'), ...
            'all_batches_var_s', var(allBatchesFlat, 0, 'omitnan'), ...
            'all_batches_min_s', min(allBatchesFlat, [], 'omitnan'), ...
            'all_batches_max_s', max(allBatchesFlat, [], 'omitnan')); %#ok<AGROW>

        fprintf('  L=%d %-13s: final=%.6gs (raw_tag=%.6gs, prep=%.6gs, alloc_prep=%.6gs) acc=%.1f%% (%d/%d)\n', ...
            tagLen, mName, meanFinal, meanRawTag, meanPrep, meanAllocPrep, ...
            100 * mean(double(sampleCorrect(sampleOkStatus)), 'omitnan'), completed, numSamples);
    end
end

if ~isempty(detailRows)
    detailTbl = struct2table(vertcat(detailRows{:}));
else
    detailTbl = table();
end
if ~isempty(summaryRows)
    summaryTbl = struct2table(vertcat(summaryRows{:}));
else
    summaryTbl = table();
end
if ~isempty(batchRows)
    batchTbl = struct2table(vertcat(batchRows{:}));
    batchTbl = sortrows(batchTbl, {'tag_bits', 'method', 'sample_index', 'batch_index'});
else
    batchTbl = table();
end
if ~isempty(batchSummaryRows)
    batchSummaryTbl = struct2table(vertcat(batchSummaryRows{:}));
else
    batchSummaryTbl = table();
end

if runTwofer && ~isempty(twoferDetailRows)
    detailTbl = [detailTbl; struct2table(vertcat(twoferDetailRows{:}))];
    summaryTbl = [summaryTbl; struct2table(vertcat(twoferSummaryRows{:}))];
elseif twoferPreserved.used
    % Reorder preserved columns to match detailTbl / summaryTbl exactly
    preservedDetailTbl = preservedDetailTbl(:, detailTbl.Properties.VariableNames);
    preservedSummaryTbl = preservedSummaryTbl(:, summaryTbl.Properties.VariableNames);
    detailTbl = [detailTbl; preservedDetailTbl];
    summaryTbl = [summaryTbl; preservedSummaryTbl];
end

detailTbl = sortCanonicalTable(detailTbl, canonicalMethods, true);
summaryTbl = sortCanonicalTable(summaryTbl, canonicalMethods, false);

% 10. Build decomposition table
decompTbl = buildDecompositionTable(summaryTbl, prepSummaryTbl, canonicalMethods);

if options.saveResults
    writetable(detailTbl, fullfile(resultDir, 'fig19_fair_sample_timing.csv'));
    writetable(summaryTbl, fullfile(resultDir, 'fig19_fair_summary.csv'));
    if ~isempty(batchTbl)
        writetable(batchTbl, fullfile(resultDir, 'fig19_fair_batch_timing.csv'));
    end
    if ~isempty(prepSummaryTbl)
        writetable(prepSummaryTbl, fullfile(resultDir, 'fig19_fair_prep_summary.csv'));
        writetable(prepDetailTbl, fullfile(resultDir, 'fig19_fair_prep_sample_timing.csv'));
        writetable(prepBatchTbl, fullfile(resultDir, 'fig19_fair_prep_batch_timing.csv'));
    end
    if ~isempty(decompTbl)
        writetable(decompTbl, fullfile(resultDir, 'fig19_fair_decomposition.csv'));
    end

    envInfo = collectEnvironment(kernelHashes);
    save(fullfile(resultDir, 'fig19_fair_results.mat'), ...
        'detailTbl', 'summaryTbl', 'batchTbl', 'batchSummaryTbl', ...
        'prepSummaryTbl', 'prepDetailTbl', 'prepBatchTbl', 'prepBatchSummaryTbl', ...
        'decompTbl', 'oneTimeCosts', ...
        'tagLengths', 'numSamples', 'rngSeed', 'actualPsduBytes', 'snrDb', ...
        'startSymbolInd', 'nTbpsMap', 'tagRepMap', 'prepRepMap', 'numBatches', ...
        'envInfo', 'twoferPreserved', '-v7.3');

    writeFairReport(resultDir, summaryTbl, detailTbl, batchSummaryTbl, ...
        prepSummaryTbl, decompTbl, oneTimeCosts, envInfo, twoferPreserved, ...
        rngSeed, actualPsduBytes, snrDb, startSymbolInd);
end

fprintf('FIG19_FAIR_DONE summary_rows=%d detail_rows=%d batch_rows=%d prep_rows=%d\n', ...
    height(summaryTbl), height(detailTbl), height(batchTbl), height(prepSummaryTbl));
end

%% ========================================================================
%  Persisted Input Loader (never invokes wlanWaveformGenerator)
%% ========================================================================
function [inputsByLen, actualPsduBytes] = loadPersistedInputs( ...
        inputsFile, rngSeed, psduBytesTarget, snrDb, startSymbolInd, numSamples)
if ~isfile(inputsFile)
    error('Fig19Fair:MissingInputsFile', ...
        'Required persisted inputs file not found: %s', inputsFile);
end
loaded = load(inputsFile);
assert(isfield(loaded, 'inputsByLen') && loaded.rngSeed == rngSeed && ...
    loaded.actualPsduBytes == psduBytesTarget && loaded.snrDb == snrDb && ...
    loaded.startSymbolInd == startSymbolInd && loaded.numSamples >= numSamples, ...
    'Persisted inputs metadata mismatch in %s.', inputsFile);
inputsByLen = loaded.inputsByLen;
actualPsduBytes = loaded.actualPsduBytes;
fprintf('  Loaded persisted inputs from %s (seed=%d, PSDU=%dB, SNR=%ddB)\n', ...
    inputsFile, rngSeed, actualPsduBytes, snrDb);
end

%% ========================================================================
%  Per-Packet Preparation (T_init / T_prep) & Tag-Region (T_tag) Kernels
%% ========================================================================
function prepR2D = r2dPreparePrefix(rxPSDU, refPSDU, startSymbolInd, numCBPS)
% R2D preparation: advance BOTH rxPSDU and refPSDU (sd.mpdu) independently
% from zero state over the untagged 13-symbol prefix (16 SERVICE zeros +
% 322 PSDU bits) to obtain their exact 6-bit BCC states at the tag boundary.
% Never encodes or caches any tag-region content.
psduPrefixLen = startSymbolInd * (numCBPS / 2) - 16;
rxPrefix = [zeros(16, 1, 'int8'); int8(rxPSDU(1:psduPrefixLen) ~= 0)];
refPrefix = [zeros(16, 1, 'int8'); int8(refPSDU(1:psduPrefixLen) ~= 0)];
[~, rxInitState] = bcc80211_encode_rate_half_stateful(rxPrefix, uint32(0));
[~, refInitState] = bcc80211_encode_rate_half_stateful(refPrefix, uint32(0));
prepR2D = struct('rxInitState', rxInitState, 'refInitState', refInitState);
end

function tag = r2dTagRegionKernel(rxPSDU, refPSDU, rxInitState, refInitState, tagLen, startSymbolInd, numCBPS)
% Restore both rxInitState and refInitState inside every timed call,
% stateful BCC-encode BOTH paths over ONLY the n*26 tag input bits, reshape
% to [52, n], and compare via the shared compareTagBlocks function.
psduStart = startSymbolInd * (numCBPS / 2) - 16 + 1;
nInputBits = tagLen * (numCBPS / 2);
idx = psduStart:(psduStart + nInputBits - 1);
rxTagInput = int8(rxPSDU(idx) ~= 0);
refTagInput = int8(refPSDU(idx) ~= 0);
[rxTagCoded, ~] = bcc80211_encode_rate_half_stateful(rxTagInput, rxInitState);
[refTagCoded, ~] = bcc80211_encode_rate_half_stateful(refTagInput, refInitState);

rxMat = reshape(rxTagCoded, numCBPS, tagLen);
refMat = reshape(refTagCoded, numCBPS, tagLen);
tag = compareTagBlocks(refMat, rxMat, true);
end

function prepRR = rapidRiderPreparePrefix(hardBits, refPSDU, startSymbolInd, numCBPS)
% Recover scrambler seed from untagged SERVICE bits and advance both the
% 7-bit scrambler LFSR and 6-bit BCC encoder over the 13-symbol prefix.
seed = recover_rapidrider_scrambler_seed(hardBits);
prefixInputLen = startSymbolInd * (numCBPS / 2);
psduPrefixLen = prefixInputLen - 16;
rawPrefix = [zeros(16, 1, 'int8'); int8(refPSDU(1:psduPrefixLen) ~= 0)];
scramSeqPrefix = int8(wlanScramble(zeros(prefixInputLen, 1, 'int8'), seed));
scramState = double(scramSeqPrefix((prefixInputLen - 6):prefixInputLen));
scrambledPrefix = bitxor(rawPrefix, scramSeqPrefix);
[~, bccState] = bcc80211_encode_rate_half_stateful(scrambledPrefix, uint32(0));
prepRR = struct('seed', seed, 'scramState', scramState, 'bccState', bccState);
end

function tag = rapidRiderTagRegionKernel(hardBits, refPSDU, scramState, bccState, tagLen, startSymbolInd, numCBPS)
% Restore scramState & bccState inside every call, continuously scramble and
% BCC-encode ONLY the n tag blocks of refPSDU, reshape to [52, n], and
% compare via the shared compareTagBlocks function (tie -> 0 per original).
psduStart = startSymbolInd * (numCBPS / 2) - 16 + 1;
nInputBits = tagLen * (numCBPS / 2);
refTagBits = int8(refPSDU(psduStart:(psduStart + nInputBits - 1)) ~= 0);
scrambledTag = int8(wlanScramble(refTagBits, scramState));
[refTagCoded, ~] = bcc80211_encode_rate_half_stateful(scrambledTag, bccState);

rxStart = startSymbolInd * numCBPS + 1;
rxEnd = (startSymbolInd + tagLen) * numCBPS;
refMat = reshape(refTagCoded, numCBPS, tagLen);
bscMat = reshape(int8(hardBits(rxStart:rxEnd) ~= 0), numCBPS, tagLen);
tag = compareTagBlocks(refMat, bscMat, false);
end

function prepFR = freeRiderPrepare(rxPSDU, refPSDU, startSymbolInd, nTbps, numDBPS)
% Convert both full payloads and compute tag-region starting offset and
% per-tag block length (nTbps * numDBPS = 4 * 26 = 104 bits).
rxBits = int8(rxPSDU(:) ~= 0);
refBits = int8(refPSDU(:) ~= 0);
baseOff = startSymbolInd * numDBPS - 16;
blockLen = nTbps * numDBPS;
prepFR = struct('rxBits', rxBits, 'refBits', refBits, 'baseOff', baseOff, 'blockLen', blockLen);
end

function tag = freeRiderTagRegionKernel(rxBits, refBits, baseOff, tagLen, blockLen)
% Slice n tag blocks (n * 104 payload bits), reshape to [104, n], and call
% the exact same compareTagBlocks function as R2D.
spanIdx = (baseOff + 1):(baseOff + tagLen * blockLen);
rxMat = reshape(rxBits(spanIdx), blockLen, tagLen);
refMat = reshape(refBits(spanIdx), blockLen, tagLen);
tag = compareTagBlocks(refMat, rxMat, true);
end

function prepTwofer = twoferPrepare(rxPSDU, crcDetector)
payload = int8(rxPSDU(:) ~= 0);
prepTwofer = struct('payload', payload, 'crcDetector', crcDetector);
end

%% ========================================================================
%  Full-Stream Reference Kernels (for pre-timing equivalence checks only)
%% ========================================================================
function tag = r2dFullStreamReference(rxPSDU, refPSDU, tagLen, startSymbolInd, numCBPS)
rxFull = bcc80211_encode_rate_half_native([zeros(16, 1, 'int8'); int8(rxPSDU(:) ~= 0); zeros(6, 1, 'int8')]);
refFull = bcc80211_encode_rate_half_native([zeros(16, 1, 'int8'); int8(refPSDU(:) ~= 0); zeros(6, 1, 'int8')]);
tag = zeros(tagLen, 1, 'int8');
baseOff = startSymbolInd * numCBPS;
for k = 1:tagLen
    idx = baseOff + (k - 1) * numCBPS + (1:numCBPS);
    noFlip = sum(refFull(idx) ~= rxFull(idx));
    flip = sum(refFull(idx) ~= (1 - rxFull(idx)));
    tag(k) = int8(flip <= noFlip);
end
end

function tag = rapidRiderFullPrefixReference(hardBits, refPSDU, tagLen, startSymbolInd, numCBPS)
seed = recover_rapidrider_scrambler_seed(hardBits);
refCoded = build_rapidrider_reference_psdu(refPSDU, seed, startSymbolInd, tagLen, numCBPS);
tag = rapidrider_block_decode(refCoded, hardBits, tagLen, startSymbolInd, numCBPS);
end

function tag = freeRiderFullReference(rxPSDU, refPSDU, tagLen, startSymbolInd, nTbps, numDBPS)
tag = zeros(tagLen, 1, 'int8');
baseOff = startSymbolInd * numDBPS - 16;
blockSpan = tagLen * nTbps * numDBPS;
spanIdx = (baseOff + 1):(baseOff + blockSpan);
rxBits = int8(rxPSDU(spanIdx) ~= 0);
refBits = int8(refPSDU(spanIdx) ~= 0);
for k = 1:tagLen
    noFlip = 0;
    flip = 0;
    for sym = 1:nTbps
        idx = ((k - 1) * nTbps + sym - 1) * numDBPS + (1:numDBPS);
        noFlip = noFlip + sum(refBits(idx) ~= rxBits(idx));
        flip = flip + sum(refBits(idx) ~= (1 - rxBits(idx)));
    end
    tag(k) = int8(flip <= noFlip);
end
end

%% ========================================================================
%  Pre-Timing Equivalence Verification (Zero / Random / Multi-Seed / 2:8)
%% ========================================================================
function verifyFairEquivalence(psduBytes, startSymbolInd, numCBPS, numDBPS)
numPsduBits = 8 * psduBytes;
testLengths = 2:8;
testSeeds = [1, 17, 63, 93, 127];

% 1. Stateful native BCC vs reference BCC (zero + random + split lengths)
sBcc = RandStream('mt19937ar', 'Seed', 776655);
bccTestLens = [16, 32, 338, 390, 416, 442, 468, 494, 520, 546, 2048];
for L = bccTestLens
    zeroBits = zeros(L, 1, 'int8');
    assert(isequal(bcc80211_encode_rate_half(zeroBits), bcc80211_encode_rate_half_stateful(zeroBits, uint32(0))), ...
        'Stateful BCC zero mismatch at L=%d.', L);
    for trial = 1:3
        bits = int8(randi(sBcc, [0, 1], L, 1));
        assert(isequal(bcc80211_encode_rate_half(bits), bcc80211_encode_rate_half_stateful(bits, uint32(0))), ...
            'Stateful BCC random mismatch at L=%d trial=%d.', L, trial);
    end
end

% 2. compareTagBlocks exact equivalence vs scalar loop (including ties)
refTie = [zeros(26, 1, 'int8'); ones(26, 1, 'int8')];
candTie = zeros(52, 1, 'int8'); % 26 diff noFlip, 26 diff flip -> exact tie
assert(isequal(compareTagBlocks(refTie, candTie, true), int8(1)), 'compareTagBlocks tie flipWinsOnTie=true failed.');
assert(isequal(compareTagBlocks(refTie, candTie, false), int8(0)), 'compareTagBlocks tie flipWinsOnTie=false failed.');

% 3. R2D dual-path stateful encoding vs full-stream encoding & loop reference
sR2D = RandStream('mt19937ar', 'Seed', 887766);
for inp = 0:4
    if inp == 0
        rxPSDU = zeros(numPsduBits, 1, 'int8');
        refPSDU = zeros(numPsduBits, 1, 'int8');
    else
        rxPSDU = int8(randi(sR2D, [0, 1], numPsduBits, 1));
        refPSDU = int8(randi(sR2D, [0, 1], numPsduBits, 1));
    end
    fullRxCoded = bcc80211_encode_rate_half([zeros(16, 1, 'int8'); rxPSDU; zeros(6, 1, 'int8')]);
    fullRefCoded = bcc80211_encode_rate_half([zeros(16, 1, 'int8'); refPSDU; zeros(6, 1, 'int8')]);
    prepR2D = r2dPreparePrefix(rxPSDU, refPSDU, startSymbolInd, numCBPS);

    % Interleave another state in between to prove zero cross-call state pollution
    otherPSDU = int8(randi(sR2D, [0, 1], numPsduBits, 1));
    otherPrep = r2dPreparePrefix(otherPSDU, otherPSDU, startSymbolInd, numCBPS);

    for L = testLengths
        psduStart = startSymbolInd * (numCBPS / 2) - 16 + 1;
        nIn = L * (numCBPS / 2);
        rxSlice = rxPSDU(psduStart:(psduStart + nIn - 1));
        refSlice = refPSDU(psduStart:(psduStart + nIn - 1));

        [rxTagCoded1, ~] = bcc80211_encode_rate_half_stateful(rxSlice, prepR2D.rxInitState);
        [refTagCoded1, ~] = bcc80211_encode_rate_half_stateful(refSlice, prepR2D.refInitState);
        % Polluting intermediate call with unrelated state
        bcc80211_encode_rate_half_stateful(otherPSDU(psduStart:(psduStart + nIn - 1)), otherPrep.rxInitState);
        [rxTagCoded2, ~] = bcc80211_encode_rate_half_stateful(rxSlice, prepR2D.rxInitState);
        [refTagCoded2, ~] = bcc80211_encode_rate_half_stateful(refSlice, prepR2D.refInitState);

        cStart = startSymbolInd * numCBPS + 1;
        cEnd = (startSymbolInd + L) * numCBPS;
        assert(isequal(rxTagCoded1, fullRxCoded(cStart:cEnd)) && isequal(rxTagCoded1, rxTagCoded2), ...
            'R2D rx tag-region coded mismatch or state pollution at inp=%d L=%d.', inp, L);
        assert(isequal(refTagCoded1, fullRefCoded(cStart:cEnd)) && isequal(refTagCoded1, refTagCoded2), ...
            'R2D ref tag-region coded mismatch or state pollution at inp=%d L=%d.', inp, L);

        tNew = r2dTagRegionKernel(rxPSDU, refPSDU, prepR2D.rxInitState, prepR2D.refInitState, L, startSymbolInd, numCBPS);
        tOld = r2dFullStreamReference(rxPSDU, refPSDU, L, startSymbolInd, numCBPS);
        assert(isequal(tNew, tOld), 'R2D tag decision mismatch at inp=%d L=%d.', inp, L);
    end
end

% 4. RapidRider stateful scrambler + BCC vs full-stream across all 127 seeds and multi-seed/random
prefLen = startSymbolInd * (numCBPS / 2);
for seed = 1:127
    sFull = int8(wlanScramble(zeros(prefLen + 8 * (numCBPS / 2), 1, 'int8'), seed));
    st13 = double(sFull((prefLen - 6):prefLen));
    for L = testLengths
        nIn = L * (numCBPS / 2);
        sTag = int8(wlanScramble(zeros(nIn, 1, 'int8'), st13));
        assert(isequal(sTag, sFull((prefLen + 1):(prefLen + nIn))), ...
            'RapidRider scrambler split mismatch at seed=%d L=%d.', seed, L);
    end
end

sRR = RandStream('mt19937ar', 'Seed', 998877);
for inp = 0:3
    if inp == 0
        refPSDU = zeros(numPsduBits, 1, 'int8');
    else
        refPSDU = int8(randi(sRR, [0, 1], numPsduBits, 1));
    end
    for seed = testSeeds
        [fullRRCoded, fullRRScram] = build_rapidrider_reference_psdu(refPSDU, seed, startSymbolInd);
        hb = int8(randi(sRR, [0, 1], numel(fullRRCoded), 1));
        hb(1:32) = fullRRCoded(1:32);

        prepRR = rapidRiderPreparePrefix(hb, refPSDU, startSymbolInd, numCBPS);
        assert(prepRR.seed == seed, 'RapidRider seed recovery mismatch (%d vs %d).', prepRR.seed, seed);

        for L = testLengths
            psduStart = prefLen - 16 + 1;
            nIn = L * (numCBPS / 2);
            tagSlice = refPSDU(psduStart:(psduStart + nIn - 1));
            scramTag = int8(wlanScramble(tagSlice, prepRR.scramState));
            [codedTag1, ~] = bcc80211_encode_rate_half_stateful(scramTag, prepRR.bccState);
            [codedTag2, ~] = bcc80211_encode_rate_half_stateful(scramTag, prepRR.bccState);

            assert(isequal(scramTag, fullRRScram((prefLen + 1):(prefLen + nIn))), ...
                'RapidRider scrambled tag slice mismatch inp=%d seed=%d L=%d.', inp, seed, L);
            cStart = startSymbolInd * numCBPS + 1;
            cEnd = (startSymbolInd + L) * numCBPS;
            assert(isequal(codedTag1, fullRRCoded(cStart:cEnd)) && isequal(codedTag1, codedTag2), ...
                'RapidRider coded tag slice mismatch or state pollution inp=%d seed=%d L=%d.', inp, seed, L);

            tNew = rapidRiderTagRegionKernel(hb, refPSDU, prepRR.scramState, prepRR.bccState, L, startSymbolInd, numCBPS);
            tOld = rapidRiderFullPrefixReference(hb, refPSDU, L, startSymbolInd, numCBPS);
            assert(isequal(tNew, tOld), 'RapidRider tag decision mismatch inp=%d seed=%d L=%d.', inp, seed, L);
        end
    end
end

% 5. PD split (pd_prepare_prefix + pd_tag_region_decode) vs pd_greedy_decode
sPd = RandStream('mt19937ar', 'Seed', 554433);
for trial = 1:10
    if trial == 1
        hb = zeros(4108, 1, 'int8');
    else
        hb = int8(randi(sPd, [0, 1], 4108, 1));
    end
    pm = pd_prepare_prefix(hb, startSymbolInd, numCBPS);
    pmCopy = pm;
    for L = testLengths
        [tTag1, cTag1] = pd_tag_region_decode(hb, pm, L, 1, startSymbolInd, numCBPS);
        [tTag2, cTag2] = pd_tag_region_decode(hb, pm, L, 1, startSymbolInd, numCBPS);
        [tFull, cFull] = pd_greedy_decode(hb, L, 1, startSymbolInd, numCBPS);
        assert(isequal(pm, pmCopy), 'PD prefixMetric mutated across call.');
        assert(isequal(tTag1, tFull) && isequal(tTag1, tTag2) && ...
            abs(cTag1 - cFull) < 1e-12 && abs(cTag1 - cTag2) < 1e-12, ...
            'PD tag-region mismatch vs full prefix at trial=%d L=%d.', trial, L);
    end
end

% 6. FreeRider vectorized compareTagBlocks vs 4-symbol nested loop reference (including ties)
sFr = RandStream('mt19937ar', 'Seed', 443322);
for trial = 1:5
    rxP = int8(randi(sFr, [0, 1], numPsduBits, 1));
    refP = int8(randi(sFr, [0, 1], numPsduBits, 1));
    if trial == 5
        % Force an exact tie on block 1 (52 matching, 52 differing bits)
        baseOff = startSymbolInd * numDBPS - 16;
        refP((baseOff + 1):(baseOff + 104)) = 0;
        rxP((baseOff + 1):(baseOff + 52)) = 0;
        rxP((baseOff + 53):(baseOff + 104)) = 1;
    end
    prepFR = freeRiderPrepare(rxP, refP, startSymbolInd, 4, numDBPS);
    for L = testLengths
        tNew = freeRiderTagRegionKernel(prepFR.rxBits, prepFR.refBits, prepFR.baseOff, L, prepFR.blockLen);
        tOld = freeRiderFullReference(rxP, refP, L, startSymbolInd, 4, numDBPS);
        assert(isequal(tNew, tOld), 'FreeRider vectorized mismatch at trial=%d L=%d.', trial, L);
    end
end

fprintf('FAIR_EQUIVALENCE_VERIFIED bcc_lens=%d seeds=127 r2d_inputs=5 pd_trials=10 fr_trials=5 lengths=2:8 (bit-exact & state-pure)\n', ...
    numel(bccTestLens));
end

%% ========================================================================
%  One-Time Static Initialization Costs
%% ========================================================================
function costs = measureOneTimeCosts()
for w = 1:3
    buildAcsLutUncached();
end
t0 = tic;
for r = 1:200
    lutOut = buildAcsLutUncached(); %#ok<NASGU>
end
pdLutBuildS = toc(t0) / 200;

for w = 1:2
    buildRapidRiderCodebookUncached();
end
t0 = tic;
for r = 1:20
    cbOut = buildRapidRiderCodebookUncached(); %#ok<NASGU>
end
rrCodebookBuildS = toc(t0) / 20;

for w = 1:2
    d = comm.CRCDetector([32 26 23 22 16 12 11 10 8 7 5 4 2 1 0], ...
        'InitialConditions', 1, 'DirectMethod', true, 'FinalXOR', 1); %#ok<NASGU>
end
t0 = tic;
for r = 1:20
    d = comm.CRCDetector([32 26 23 22 16 12 11 10 8 7 5 4 2 1 0], ...
        'InitialConditions', 1, 'DirectMethod', true, 'FinalXOR', 1); %#ok<NASGU>
end
twoferCrcInitS = toc(t0) / 20;

costs = struct( ...
    'pd_acs_lut_build_s', pdLutBuildS, ...
    'rapidrider_service_codebook_build_s', rrCodebookBuildS, ...
    'twofer_crc_detector_init_s', twoferCrcInitS);
fprintf('  One-time static costs: PD_LUT=%.6gs, RR_codebook=%.6gs, Twofer_CRC_init=%.6gs (R2D uses no pre-cached ref)\n', ...
    pdLutBuildS, rrCodebookBuildS, twoferCrcInitS);
end

function lut = buildAcsLutUncached()
prev0 = zeros(64, 1);
prev1 = zeros(64, 1);
bCost0 = zeros(64, 4);
bCost1 = zeros(64, 4);
for nextState = 0:63
    input = bitshift(nextState, -5);
    pBase = bitand(bitshift(nextState, 1), 63);
    prev0(nextState + 1) = pBase + 1;
    prev1(nextState + 1) = pBase + 2;
    for p = 0:1
        state = pBase + p;
        d1 = bitand(state, 1);
        d2 = bitand(bitshift(state, -1), 1);
        d4 = bitand(bitshift(state, -3), 1);
        d5 = bitand(bitshift(state, -4), 1);
        d6 = bitand(bitshift(state, -5), 1);
        e0 = mod(input + d1 + d2 + d4 + d5, 2);
        e1 = mod(input + d1 + d4 + d5 + d6, 2);
        for rx = 0:3
            rx0 = bitshift(rx, -1);
            rx1 = bitand(rx, 1);
            cost = double(e0 ~= rx0) + double(e1 ~= rx1);
            if p == 0
                bCost0(nextState + 1, rx + 1) = cost;
            else
                bCost1(nextState + 1, rx + 1) = cost;
            end
        end
    end
end
lut = struct('prev0', prev0, 'prev1', prev1, 'bCost0', bCost0, 'bCost1', bCost1);
end

function cb = buildRapidRiderCodebookUncached()
cb = zeros(127, 32, 'int8');
for candidate = 1:127
    init = int8(dec2bin(candidate, 7).' - '0');
    scrambledService = int8(wlanScramble(zeros(16, 1), double(init)));
    cb(candidate, :) = bcc80211_encode_rate_half(scrambledService).';
end
end

%% ========================================================================
%  Separate Per-Packet Preparation Benchmark (T_init / T_prep)
%% ========================================================================
function [prepSummaryTbl, prepDetailTbl, prepBatchTbl, prepBatchSummaryTbl, prepSampleMatrix] = benchmarkFixedPrep( ...
        inputsByLen, tagLengths, numSamples, allMethods, prepRepMap, ...
        warmupsPerBatch, numBatches, batchSeed, startSymbolInd, numCBPS, numDBPS, ...
        nTbpsMap, actualPsduBytes, snrDb, rngSeed, crcDet)
numLens = numel(tagLengths);
numM = numel(allMethods);
prepBatchTimes = nan(numLens, numM, numSamples, numBatches);
batchRows = cell(0, 1);

[lenGrid, mGrid, sGrid] = ndgrid(1:numLens, 1:numM, 1:numSamples);
jobList = [lenGrid(:), mGrid(:), sGrid(:)];
numJobs = size(jobList, 1);

for b = 1:numBatches
    bs = RandStream('mt19937ar', 'Seed', batchSeed + b);
    order = randperm(bs, numJobs);
    for jIdx = 1:numJobs
        job = jobList(order(jIdx), :);
        li = job(1);
        mi = job(2);
        si = job(3);

        tagLen = tagLengths(li);
        mName = char(allMethods(mi));
        sd = inputsByLen{tagLen - 1}{si};
        reps = prepRepMap.(mName);

        switch mName
            case 'R2D'
                fn = @() r2dPreparePrefix(sd.rxPSDU1, sd.mpdu, startSymbolInd, numCBPS);
            case 'PD'
                fn = @() pd_prepare_prefix(sd.hardBits1, startSymbolInd, numCBPS);
            case 'RapidRider'
                fn = @() rapidRiderPreparePrefix(sd.hardBits1, sd.mpdu, startSymbolInd, numCBPS);
            case 'FreeRider'
                fn = @() freeRiderPrepare(sd.rxPSDU4, sd.mpdu, startSymbolInd, nTbpsMap.FreeRider, numDBPS);
            case 'TwoferScatter'
                fn = @() twoferPrepare(sd.rxPSDU2, crcDet);
        end

        [elapsedS, ~] = timeKernel(fn, reps, warmupsPerBatch);
        prepBatchTimes(li, mi, si, b) = elapsedS;
        batchRows{end+1, 1} = struct( ...
            'method', string(mName), ...
            'tag_bits', tagLen, ...
            'sample_index', si, ...
            'batch_index', b, ...
            'execution_order', jIdx, ...
            'repetitions', reps, ...
            'warmup_calls', warmupsPerBatch, ...
            'prep_batch_time_s', elapsedS, ...
            'status', "ok"); %#ok<AGROW>
    end
    fprintf('  Completed T_prep batch %d/%d (%d jobs, interleaved)\n', b, numBatches, numJobs);
end

detailRows = cell(0, 1);
summaryRows = cell(0, 1);
batchSummaryRows = cell(0, 1);
prepSampleMatrix = nan(numLens, numM, numSamples);

for li = 1:numLens
    tagLen = tagLengths(li);
    for mi = 1:numM
        mName = char(allMethods(mi));
        repsPerBatch = prepRepMap.(mName);
        totalReps = repsPerBatch * numBatches;
        nTbps = nTbpsMap.(mName);
        sampleTimes = nan(numSamples, 1);
        sampleBatchStds = nan(numSamples, 1);
        for si = 1:numSamples
            sd = inputsByLen{tagLen - 1}{si};
            bVec = squeeze(prepBatchTimes(li, mi, si, :));
            sampleTimes(si) = mean(bVec);
            sampleBatchStds(si) = std(bVec, 0);
            prepSampleMatrix(li, mi, si) = sampleTimes(si);
            detailRows{end+1, 1} = struct( ...
                'method', string(mName), ...
                'tag_bits', tagLen, ...
                'sample_index', si, ...
                'prep_time_s', sampleTimes(si), ...
                'batch_std_s', sampleBatchStds(si), ...
                'repetitions', totalReps, ...
                'warmup_calls', warmupsPerBatch * numBatches, ...
                'n_tbps', nTbps, ...
                'psdu_bytes', actualPsduBytes, ...
                'snr_db', snrDb, ...
                'scrambler_seed', sd.scramSeed, ...
                'status', "ok"); %#ok<AGROW>
        end
        prepDesc = methodPrepDesc(mName);
        summaryRows{end+1, 1} = struct( ...
            'method', string(mName), ...
            'tag_bits', tagLen, ...
            'prep_time_s', mean(sampleTimes), ...
            'std_time_s', std(sampleTimes, 0), ...
            'median_time_s', median(sampleTimes), ...
            'min_time_s', min(sampleTimes), ...
            'max_time_s', max(sampleTimes), ...
            'samples', numSamples, ...
            'repetitions', totalReps, ...
            'warmup_calls', warmupsPerBatch * numBatches, ...
            'n_tbps', nTbps, ...
            'psdu_bytes', actualPsduBytes, ...
            'snr_db', snrDb, ...
            'prep_scope', string(prepDesc), ...
            'source', "Fixed per-packet prep (seed=" + string(rngSeed) + ", " + ...
                string(numBatches) + " interleaved batches x " + string(repsPerBatch) + " reps)"); %#ok<AGROW>
        allB = reshape(prepBatchTimes(li, mi, :, :), [], 1);
        batchSummaryRows{end+1, 1} = struct( ...
            'method', string(mName), ...
            'tag_bits', tagLen, ...
            'num_batches', numBatches, ...
            'reps_per_batch', repsPerBatch, ...
            'mean_prep_time_s', mean(sampleTimes), ...
            'across_sample_std_s', std(sampleTimes, 0), ...
            'mean_within_sample_batch_std_s', mean(sampleBatchStds), ...
            'all_batches_std_s', std(allB, 0)); %#ok<AGROW>
    end
end

prepDetailTbl = sortCanonicalTable(struct2table(vertcat(detailRows{:})), allMethods, true);
prepSummaryTbl = sortCanonicalTable(struct2table(vertcat(summaryRows{:})), allMethods, false);
prepBatchTbl = sortrows(struct2table(vertcat(batchRows{:})), {'tag_bits', 'method', 'sample_index', 'batch_index'});
prepBatchSummaryTbl = struct2table(vertcat(batchSummaryRows{:}));
end

function decompTbl = buildDecompositionTable(summaryTbl, prepSummaryTbl, canonicalMethods)
if isempty(summaryTbl) || isempty(prepSummaryTbl)
    decompTbl = table();
    return;
end
rows = cell(height(summaryTbl), 1);
for k = 1:height(summaryTbl)
    sr = summaryTbl(k, :);
    pr = prepSummaryTbl(prepSummaryTbl.method == sr.method & prepSummaryTbl.tag_bits == sr.tag_bits, :);
    if isempty(pr)
        tInit = NaN;
        stdInit = NaN;
        prepScope = "";
    else
        tInit = pr.prep_time_s(1);
        stdInit = pr.std_time_s(1);
        prepScope = pr.prep_scope(1);
    end
    tRawTag = sr.raw_tag_time_s;
    tAllocPrep = sr.allocated_prep_time_s;
    tMain = sr.decode_time_s;
    tSum = tInit + tRawTag;
    if sr.method == "RapidRider"
        compNote = "Main figure includes T_prep allocated over N_service=n decoded tag symbols: final_time_s = raw_tag_time_s + (n/n)*prep_time_s";
    elseif sr.method == "TwoferScatter"
        compNote = "Main figure uses carried-over full-packet CRC-32 early-stop T_tag (already includes ~2us payload cast inside twoferV0HardDecode)";
    else
        compNote = "Main figure uses tag-region T_tag only; T_total_sum = T_init + raw_tag_time_s shown for segmented reference";
    end
    rows{k} = struct( ...
        'method', sr.method, ...
        'tag_bits', sr.tag_bits, ...
        'T_init_s', tInit, ...
        'T_init_std_s', stdInit, ...
        'raw_tag_time_s', tRawTag, ...
        'allocation_symbols', sr.allocation_symbols, ...
        'prep_per_symbol_s', sr.prep_per_symbol_s, ...
        'allocated_prep_time_s', tAllocPrep, ...
        'main_plot_time_s', tMain, ...
        'T_total_sum_s', tSum, ...
        'init_share_pct', 100 * tInit / tSum, ...
        'success_rate', sr.success_rate, ...
        'crc_pass_rate', sr.crc_pass_rate, ...
        'n_tbps', sr.n_tbps, ...
        'prep_scope', prepScope, ...
        'tag_scope', sr.timing_scope, ...
        'composition_note', string(compNote));
end
decompTbl = sortCanonicalTable(struct2table(vertcat(rows{:})), canonicalMethods, false);
end

%% ========================================================================
%  Utilities & Reporting
%% ========================================================================
function [elapsedS, out] = timeKernel(fn, reps, warmups)
for w = 1:warmups
    fn();
end
t0 = tic;
for r = 1:reps
    out = fn();
end
elapsedS = toc(t0) / reps;
end

function reps = selectTwoferReps(tagLen)
if tagLen <= 4
    reps = 5;
elseif tagLen == 5
    reps = 2;
else
    reps = 1;
end
end

function tbl = sortCanonicalTable(tbl, canonicalMethods, hasSampleIdx)
if isempty(tbl)
    return;
end
[~, mRank] = ismember(tbl.method, canonicalMethods);
tbl.tmp_mRank = mRank;
if hasSampleIdx
    tbl = sortrows(tbl, {'tag_bits', 'tmp_mRank', 'sample_index'});
else
    tbl = sortrows(tbl, {'tag_bits', 'tmp_mRank'});
end
tbl.tmp_mRank = [];
end

function statusStr = resolveSummaryStatus(completed, numSamples)
if completed == numSamples
    statusStr = "complete";
elseif completed > 0
    statusStr = "partial";
else
    statusStr = "failed";
end
end

function h = extractHash(kernelHashes, fileName)
h = '';
for k = 1:size(kernelHashes, 1)
    if strcmp(kernelHashes{k, 1}, fileName)
        h = kernelHashes{k, 2};
        return;
    end
end
end

function [ifaceDesc, refReq, scopeDesc] = methodFairMetadata(mName)
switch mName
    case 'R2D'
        ifaceDesc = 'Decoded rxPSDU (2032b) + refPSDU (2032b) + restored rxInitState & refInitState (no ref pre-cache)';
        refReq = 1;
        scopeDesc = 'Tag-region only: restore rx/ref states + dual-path stateful comm.ConvolutionalEncoder over n*26 bits + shared compareTagBlocks';
    case 'PD'
        ifaceDesc = 'Pre-FEC hard coded bits (4108b) + precomputed prefixMetric, no reference';
        refReq = 0;
        scopeDesc = 'Tag-region only: copy prefixMetric + slice n*52 coded bits + n-block two-hypothesis 64-state ACS LUT & decision';
    case 'RapidRider'
        ifaceDesc = 'Pre-FEC hard coded bits (4108b) + refPSDU (2032b) + measured T_prep (N_service=n)';
        refReq = 1;
        scopeDesc = 'Tag-region (restore states + continuous wlanScramble + stateful BCC over n*26 bits + compareTagBlocks) + allocated T_prep (n/N_service*T_prep, N_service=n)';
    case 'FreeRider'
        ifaceDesc = 'Pre-cast rxBits (2032b) + refBits (2032b) + baseOff';
        refReq = 1;
        scopeDesc = 'Tag-region only: slice & reshape n*4*26 payload bits into [104, n] + shared compareTagBlocks';
    case 'TwoferScatter'
        ifaceDesc = 'Decoded rxPSDU (2032b), no reference';
        refReq = 0;
        scopeDesc = 'Full-packet v0 hard DFS candidate enumeration + pattern repair + MAC CRC-32 early-stop';
end
end

function prepDesc = methodPrepDesc(mName)
switch mName
    case 'R2D'
        prepDesc = 'Dual-path rxPSDU & refPSDU 13-sym prefix BCC (2 x 338b -> rxInitState, refInitState; zero tag bits encoded)';
    case 'PD'
        prepDesc = '64-state ACS LUT prefix Viterbi over symbols 0..12 (338 steps -> prefixMetric)';
    case 'RapidRider'
        prepDesc = 'SERVICE scrambler seed recovery + 13-sym prefix scramble & BCC -> scramState (7b) & bccState (6b)';
    case 'FreeRider'
        prepDesc = 'Cast rxPSDU & refPSDU (2032b each) to int8 bits + compute baseOff & blockLen=104';
    case 'TwoferScatter'
        prepDesc = 'Cast rxPSDU (2032b) to int8 payload + bind pre-initialized comm.CRCDetector';
end
end

function hashes = computeFileHashes(fileList)
hashes = cell(numel(fileList), 2);
md = java.security.MessageDigest.getInstance('SHA-256');
for k = 1:numel(fileList)
    p = fileList{k};
    [~, name, ext] = fileparts(p);
    hashes{k, 1} = [name ext];
    if isfile(p)
        fid = fopen(p, 'r');
        bytes = fread(fid, Inf, '*uint8');
        fclose(fid);
        % Normalize CRLF -> LF so hashes are consistent across Windows/Linux/macOS.
        bytes(bytes == uint8(13)) = [];
        md.reset();
        md.update(bytes);
        digest = typecast(md.digest(), 'uint8');
        hashes{k, 2} = lower(reshape(dec2hex(digest, 2).', 1, []));
    else
        hashes{k, 2} = 'missing';
    end
end
end

function envInfo = collectEnvironment(kernelHashes)
envInfo = struct();
envInfo.matlabVersion = version;
envInfo.os = computer('arch');
envInfo.numCores = feature('numcores');
envInfo.compThreads = maxNumCompThreads;
v = ver;
envInfo.toolboxes = strjoin(string({v.Name}), ', ');
envInfo.kernelHashes = kernelHashes;
envInfo.timestamp = char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss'));
end

function writeFairReport(resultDir, summaryTbl, detailTbl, batchSummaryTbl, ...
        prepSummaryTbl, decompTbl, oneTimeCosts, envInfo, twoferPreserved, ...
        rngSeed, psduBytes, snrDb, startSymbolInd)
reportPath = fullfile(resultDir, 'fig19_fair_report.md');
fid = fopen(reportPath, 'w', 'n', 'UTF-8');
if fid < 0
    warning('Could not write %s.', reportPath);
    return;
end
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>

fprintf(fid, '# Fig. 19 Fair Comparison Benchmark Report\n\n');
fprintf(fid, '- Timestamp (this round): %s\n', envInfo.timestamp);
fprintf(fid, '- MATLAB: %s (%s)\n', envInfo.matlabVersion, envInfo.os);
fprintf(fid, '- CPU cores: %d, CompThreads: %d\n', envInfo.numCores, envInfo.compThreads);
fprintf(fid, '- Simulation config: 802.11n CBW20, MCS0, BCC 1/2, PSDU=%d bytes (79 OFDM symbols), startSymbolInd=%d, AWGN SNR=%d dB, RNG seed=%d (reused from fig19_direct_inputs.mat)\n', ...
    psduBytes, startSymbolInd, snrDb, rngSeed);
fprintf(fid, '- N_tbps per method: R2D=1, PD=1, RapidRider=1, FreeRider=4, TwoferScatter=2\n');
fprintf(fid, '- Fairness rules applied:\n');
fprintf(fid, '  1. R2D: Both rxPSDU1 and refPSDU (sd.mpdu) advance independently from zero over the 13-symbol prefix during preparation (no pre-cached reference tag bits); main T_tag stateful-BCC-encodes both paths over n*26 bits and compares via shared `compareTagBlocks`.\n');
fprintf(fid, '  2. FreeRider: Preserves N_tbps=4 (104 payload bits per tag bit), reshapes n blocks into `[104, n]`, and calls the exact same `compareTagBlocks` function as R2D.\n');
fprintf(fid, '  3. RapidRider: Independently measures T_prep (seed recovery + 13-symbol prefix scramble/BCC) and T_tag (stateful scramble + BCC + `compareTagBlocks`). Each packet decodes n tag symbols (`N_service = n`, `N_tbps = 1`), so `prep_per_symbol_s = T_prep / n`, `allocated_prep_time_s = (n / n) * T_prep = T_prep`, and `final_time_s = raw_tag_time_s + T_prep`.\n');
fprintf(fid, '  4. PD: Retains tag-region ACS decode scope (T_tag) with T_init recorded separately.\n');
if twoferPreserved.used
    fprintf(fid, '  5. TwoferScatter: Loaded (7 summary rows, 56 sample rows) from `%s` (timestamp `%s`, MATLAB `%s`, kernel SHA-256 `%s`).\n', ...
        twoferPreserved.sourceDir, twoferPreserved.envInfo.timestamp, ...
        twoferPreserved.envInfo.matlabVersion, twoferPreserved.hashSha256);
end
fprintf(fid, '- Total summary rows: %d, detail rows: %d\n\n', height(summaryTbl), height(detailTbl));

fprintf(fid, '## One-Time Static Initialization Costs (Outside Per-Packet T_prep & T_tag)\n\n');
fprintf(fid, '| Item | Measured Time (s) | Scope |\n');
fprintf(fid, '|---|---:|---|\n');
fprintf(fid, '| PD 64-state ACS LUT build | %.6g | One-time static LUT initialization |\n', oneTimeCosts.pd_acs_lut_build_s);
fprintf(fid, '| RapidRider 127x32 SERVICE codebook | %.6g | One-time static codebook initialization |\n', oneTimeCosts.rapidrider_service_codebook_build_s);
fprintf(fid, '| TwoferScatter `comm.CRCDetector` init | %.6g | One-time CRC-32 System object setup |\n\n', oneTimeCosts.twofer_crc_detector_init_s);

fprintf(fid, '## Main Figure Summary (`decode_time_s` / `final_time_s`)\n\n');
fprintf(fid, '| Method | Tag bits | Final Mean (s) | Raw T_tag (s) | T_prep (s) | Alloc Sym | Alloc Prep (s) | Std (s) | Tag Acc | CRC Pass | Status |\n');
fprintf(fid, '|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|\n');
for k = 1:height(summaryTbl)
    r = summaryTbl(k, :);
    if isnan(r.crc_pass_rate)
        crcPassStr = 'NaN (N/A)';
    else
        crcPassStr = sprintf('%.1f%%', 100 * r.crc_pass_rate);
    end
    if isnan(r.allocation_symbols)
        allocStr = 'N/A';
    else
        allocStr = sprintf('%d', r.allocation_symbols);
    end
    fprintf(fid, '| %s | %d | %.6g | %.6g | %.6g | %s | %.6g | %.6g | %.1f%% | %s | %s |\n', ...
        r.method, r.tag_bits, r.decode_time_s, r.raw_tag_time_s, r.prep_time_s, ...
        allocStr, r.allocated_prep_time_s, r.std_time_s, 100 * r.success_rate, crcPassStr, r.status);
end

if ~isempty(prepSummaryTbl)
    fprintf(fid, '\n## Per-Packet Preparation Overhead (T_prep / T_init, Independent of n)\n\n');
    fprintf(fid, '| Method | Mean T_prep across 2:8 (s) | Min across n (s) | Max across n (s) | Prep Scope |\n');
    fprintf(fid, '|---|---:|---:|---:|---|\n');
    for m = ["R2D", "PD", "RapidRider", "FreeRider", "TwoferScatter"]
        sub = prepSummaryTbl(prepSummaryTbl.method == m, :);
        if ~isempty(sub)
            fprintf(fid, '| %s | %.6g | %.6g | %.6g | %s |\n', ...
                m, mean(sub.prep_time_s), min(sub.prep_time_s), max(sub.prep_time_s), sub.prep_scope(1));
        end
    end
end

if ~isempty(decompTbl)
    fprintf(fid, '\n## Decomposition & Prep Allocation Table\n\n');
    fprintf(fid, '| Method | Tag bits | T_init (s) | Raw T_tag (s) | Alloc Sym | Prep/Sym (s) | Alloc Prep (s) | Main Plot (s) | T_total_sum (s) |\n');
    fprintf(fid, '|---|---:|---:|---:|---:|---:|---:|---:|---:|\n');
    for k = 1:height(decompTbl)
        r = decompTbl(k, :);
        if isnan(r.allocation_symbols)
            allocStr = 'NaN';
            ppsStr = 'NaN';
        else
            allocStr = sprintf('%d', r.allocation_symbols);
            ppsStr = sprintf('%.6g', r.prep_per_symbol_s);
        end
        fprintf(fid, '| %s | %d | %.6g | %.6g | %s | %s | %.6g | %.6g | %.6g |\n', ...
            r.method, r.tag_bits, r.T_init_s, r.raw_tag_time_s, allocStr, ppsStr, ...
            r.allocated_prep_time_s, r.main_plot_time_s, r.T_total_sum_s);
    end
end

if ~isempty(batchSummaryTbl)
    fprintf(fid, '\n## Multi-Batch Stability & Variance (T_tag, 4 Fast Methods, All Batches Retained)\n\n');
    fprintf(fid, '| Method | Tag bits | Batches | Reps/Batch | Raw T_tag Mean (s) | Final Mean (s) | Across-Sample Std (s) | Mean Within-Sample Batch Std (s) |\n');
    fprintf(fid, '|---|---:|---:|---:|---:|---:|---:|---:|\n');
    for k = 1:height(batchSummaryTbl)
        r = batchSummaryTbl(k, :);
        fprintf(fid, '| %s | %d | %d | %d | %.6g | %.6g | %.6g | %.6g |\n', ...
            r.method, r.tag_bits, r.num_batches, r.reps_per_batch, r.mean_raw_tag_time_s, ...
            r.mean_final_time_s, r.across_sample_std_s, r.mean_within_sample_batch_std_s);
    end
end

fprintf(fid, '\n## Kernel SHA-256\n\n');
for k = 1:size(envInfo.kernelHashes, 1)
    fprintf(fid, '- `%s`: `%s`\n', envInfo.kernelHashes{k, 1}, envInfo.kernelHashes{k, 2});
end
end

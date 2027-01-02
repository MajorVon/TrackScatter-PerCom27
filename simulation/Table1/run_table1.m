function results = run_table1(varargin)
% =========================================================================
% Default configuration (override via Name-Value arguments)
% =========================================================================
default_MCS           = 0:7;
default_numSymbols    = 20;
default_tagSymbolInd  = 13;
default_numMaskTrials = 128;
default_seed          = 7;
% =========================================================================

scriptDir = fileparts(mfilename('fullpath'));

p = inputParser;
addParameter(p, 'MCS', default_MCS);
addParameter(p, 'numSymbols', default_numSymbols);
addParameter(p, 'tagSymbolInd', default_tagSymbolInd);
addParameter(p, 'numMaskTrials', default_numMaskTrials);
addParameter(p, 'seed', default_seed);
addParameter(p, 'outDir', fullfile(scriptDir, 'results'));
parse(p, varargin{:});
opt = p.Results;

validateattributes(opt.MCS, {'numeric'}, ...
    {'vector', 'integer', '>=', 0, '<=', 7});
validateattributes(opt.numMaskTrials, {'numeric'}, ...
    {'scalar', 'integer', 'positive'});
validateattributes(opt.numSymbols, {'numeric'}, ...
    {'scalar', 'integer', 'positive'});
validateattributes(opt.tagSymbolInd, {'numeric'}, ...
    {'scalar', 'integer', 'nonnegative'});

if ~exist(opt.outDir, 'dir')
    mkdir(opt.outDir);
end

rng(opt.seed, 'twister');
trellis = poly2trellis(7, [133 171]);
assertTrellisBitOrder(trellis);
modNames = ["BPSK", "QPSK", "QPSK", "16-QAM", ...
    "16-QAM", "64-QAM", "64-QAM", "64-QAM"];

nRows = numel(opt.MCS);
mcsColumn = zeros(nRows, 1);
modColumn = strings(nRows, 1);
rateColumn = strings(nRows, 1);
patternColumn = strings(nRows, 1);
weightColumn = strings(nRows, 1);
validColumn = strings(nRows, 1);
metricColumn = zeros(nRows, 1);

for row = 1:nRows
    mcs = opt.MCS(row);
    cfg = wlanHTConfig('MCS', mcs, 'ChannelBandwidth', 'CBW20', ...
        'ChannelCoding', 'BCC');
    rateInfo = wlan.internal.getRateTable(cfg);

    nCBPS = rateInfo.NCBPS;
    nBPSCS = rateInfo.NBPSCS;
    rateName = rateToString(rateInfo.Rate);

    [mask, pattern, dataIndependent] = deriveRotationMask( ...
        nCBPS, nBPSCS, opt.numMaskTrials);
    assert(dataIndependent, ...
        'The rotation mask was data-dependent for MCS %d.', mcs);

    % Full-packet difference mask: one rotated OFDM symbol, with unchanged
    % symbols before and after it. The fixed zero final state implements the
    % selected packet-level 0->0 legality condition.
    assert(opt.tagSymbolInd < opt.numSymbols, ...
        'tagSymbolInd=%d is outside the %d-symbol packet.', ...
        opt.tagSymbolInd, opt.numSymbols);
    packetMask = zeros(opt.numSymbols * nCBPS, 1, 'int8');
    tagIndices = opt.tagSymbolInd * nCBPS + (1:nCBPS);
    packetMask(tagIndices) = mask;

    metric = minimumPathMetric(packetMask, rateName, trellis);
    assert(minimumPathMetric(zeros(size(packetMask), 'int8'), ...
        rateName, trellis) == 0, ...
        'The all-zero packet mask failed the legality check for MCS %d.', mcs);
    isValid = (metric == 0);

    mcsColumn(row) = mcs;
    modColumn(row) = modNames(mcs + 1);
    rateColumn(row) = rateName;
    patternColumn(row) = pattern;
    weightColumn(row) = sprintf('%d/%d', sum(mask), nCBPS);
    validColumn(row) = string(ternary(isValid, 'Yes', 'No'));
    metricColumn(row) = metric;
end

results = table(mcsColumn, modColumn, rateColumn, patternColumn, ...
    weightColumn, validColumn, metricColumn, ...
    'VariableNames', {'MCS', 'Modulation', 'Rate', 'MaskPattern', ...
    'FlipWeight', 'BCCValid', 'PacketMinPathMetric'});

fprintf('\n===== Full-packet BCC legality for one tag-state-1 symbol =====\n');
fprintf('Packet length: %d HT-Data symbols; tag symbol index: %d (0-based).\n', ...
    opt.numSymbols, opt.tagSymbolInd);
fprintf('Metric: minimum hard-decision Hamming path metric; zero initial and final states.\n');
fprintf('Punctured mother-code positions are erasures and add zero cost.\n\n');
printResultTable(1, results);

csvPath = fullfile(opt.outDir, 'table1_bcc_mask_metrics.csv');
matPath = fullfile(opt.outDir, 'table1_bcc_mask_metrics.mat');
writetable(results, csvPath);
if strcmp(char(java.io.File(opt.outDir).getCanonicalPath()), ...
          char(java.io.File(fullfile(scriptDir, 'results')).getCanonicalPath()))
    opt.outDir = 'results';
end
save(matPath, 'results', 'opt');
fprintf('-------------------------------------------------------------------------\n');
fprintf('  [Table1 Done] Saved results to: %s\n', csvPath);
fprintf('=========================================================================\n');

end

function assertTrellisBitOrder(trellis)
% Keep the hand-written state/output bit ordering consistent with MATLAB.

for state = 0:63
    d1 = bitand(state, 1);
    d2 = bitand(bitshift(state, -1), 1);
    d4 = bitand(bitshift(state, -3), 1);
    d5 = bitand(bitshift(state, -4), 1);
    d6 = bitand(bitshift(state, -5), 1);

    for inputBit = 0:1
        expectedNext = bitand( ...
            bitshift(inputBit, 5) + bitshift(state, -1), 63);
        expectedOutput = [ ...
            mod(inputBit + d1 + d2 + d4 + d5, 2); ...
            mod(inputBit + d1 + d4 + d5 + d6, 2)];
        actualOutput = convenc(inputBit, trellis, [], state);

        assert(trellis.nextStates(state + 1, inputBit + 1) == expectedNext, ...
            'The MATLAB trellis state transition disagrees with the explicit state convention.');
        assert(isequal(double(actualOutput(:)), double(expectedOutput(:))), ...
            'The MATLAB trellis output ordering disagrees with the explicit bit convention.');
    end
end
end

function [mask, pattern, dataIndependent] = deriveRotationMask( ...
    nCBPS, nBPSCS, numTrials)
% Derive, rather than assume, the mask through the standard mapper chain.

mask = [];
dataIndependent = true;

for trial = 1:numTrials
    codedBits = int8(randi([0 1], nCBPS, 1));
    interleaved = wlanBCCInterleave(codedBits, 'VHT', nCBPS, 'CBW20');
    symbols = wlanConstellationMap(interleaved, nBPSCS);
    rotatedBits = wlanConstellationDemap(-symbols, 0, nBPSCS, 'hard');
    recovered = wlanBCCDeinterleave(rotatedBits, 'VHT', nCBPS, 'CBW20');
    trialMask = int8(xor(logical(codedBits), logical(recovered)));

    if isempty(mask)
        mask = trialMask;
    elseif ~isequal(mask, trialMask)
        dataIndependent = false;
    end
end

% Express the mask in mapper-input order as the repeated per-subcarrier
% label pattern used in the paper table.
interleavedMask = wlanBCCInterleave(mask, 'VHT', nCBPS, 'CBW20');
patterns = reshape(interleavedMask, nBPSCS, []).';
assert(all(all(patterns == patterns(1, :))), ...
    'The mapper-input mask is not constant across data subcarriers.');
pattern = string(sprintf('%d', patterns(1, :)));
end

function metric = minimumPathMetric(observedBits, rateName, trellis)
% Viterbi add-compare-select recursion with punctured bits as erasures.

[rateValue, puncturePattern] = rateParameters(rateName);
nInputBits = round(numel(observedBits) * rateValue);
motherLength = 2 * nInputBits;

keep = repmat(puncturePattern(:), ...
    ceil(motherLength / numel(puncturePattern)), 1);
keep = logical(keep(1:motherLength));
assert(sum(keep) == numel(observedBits), ...
    'Puncturing pattern does not match the observed sequence length.');

observations = nan(motherLength, 1);
observations(keep) = double(observedBits(:));

nStates = trellis.numStates;
nOutputBits = log2(trellis.numOutputSymbols);
assert(nOutputBits == 2, 'Expected a rate-1/2 mother trellis.');

branchOutputs = zeros(nStates, 2, nOutputBits);
for state = 0:(nStates - 1)
    for inputBit = 0:1
        encoded = convenc(inputBit, trellis, [], state);
        branchOutputs(state + 1, inputBit + 1, :) = encoded(:);
        assert(trellis.nextStates(state + 1, inputBit + 1) >= 0);
    end
end

pathMetric = inf(nStates, 1);
pathMetric(1) = 0; % Difference encoder starts from the all-zero state.

for step = 1:nInputBits
    target = observations((step - 1) * 2 + (1:2));
    known = ~isnan(target);
    nextMetric = inf(nStates, 1);

    for state = 0:(nStates - 1)
        if isinf(pathMetric(state + 1))
            continue;
        end

        for inputBit = 0:1
            nextState = trellis.nextStates(state + 1, inputBit + 1);
            output = squeeze(branchOutputs(state + 1, inputBit + 1, :));
            branchMetric = sum(output(known) ~= target(known));
            candidate = pathMetric(state + 1) + branchMetric;
            if candidate < nextMetric(nextState + 1)
                nextMetric(nextState + 1) = candidate;
            end
        end
    end
    pathMetric = nextMetric;
end

metric = pathMetric(1); % Full-packet difference path must end in state zero.
end

function rateName = rateToString(rateValue)
if abs(rateValue - 1/2) < eps
    rateName = "1/2";
elseif abs(rateValue - 2/3) < eps
    rateName = "2/3";
elseif abs(rateValue - 3/4) < eps
    rateName = "3/4";
elseif abs(rateValue - 5/6) < eps
    rateName = "5/6";
else
    error('Unsupported BCC rate: %.12g', rateValue);
end
end

function [rateValue, pattern] = rateParameters(rateName)
switch char(rateName)
    case '1/2'
        rateValue = 1/2;
        pattern = [1 1];
    case '2/3'
        rateValue = 2/3;
        pattern = [1 1 1 0];
    case '3/4'
        rateValue = 3/4;
        pattern = [1 1 1 0 0 1];
    case '5/6'
        rateValue = 5/6;
        pattern = [1 1 1 0 0 1 1 0 0 1];
    otherwise
        error('Unsupported BCC rate: %s', rateName);
end
end

function printResultTable(fid, results)
fprintf(fid, '%-4s %-10s %-6s %-12s %-12s %-11s %s\n', ...
    'MCS', 'Modulation', 'Rate', 'Mask pattern', 'Flip weight', ...
    'BCC-valid?', 'Packet min metric');
fprintf(fid, '%s\n', repmat('-', 1, 84));
for row = 1:height(results)
    fprintf(fid, '%-4d %-10s %-6s %-12s %-12s %-11s %d\n', ...
        results.MCS(row), results.Modulation(row), results.Rate(row), ...
        results.MaskPattern(row), results.FlipWeight(row), ...
        results.BCCValid(row), results.PacketMinPathMetric(row));
end
end

function out = ternary(condition, whenTrue, whenFalse)
if condition
    out = whenTrue;
else
    out = whenFalse;
end
end

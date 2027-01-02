function prefixMetric = pd_prepare_prefix(codedBits, startSymbolInd, numCBPSS)
%PD_PREPARE_PREFIX Fixed per-packet prefix ACS pass for Pairwise Decode (PD).
%
% Advances the 64-state BCC Viterbi path metric from step 1 through the
% untagged prefix (symbols 0 .. startSymbolInd-1), independent of tagLen.

arguments
    codedBits {mustBeNumericOrLogical}
    startSymbolInd (1,1) double {mustBeNonnegative,mustBeInteger}
    numCBPSS (1,1) double {mustBePositive,mustBeInteger}
end

lut = pd_acs_lut();
prev0 = lut.prev0;
prev1 = lut.prev1;
bCost0 = lut.bCost0;
bCost1 = lut.bCost1;

prefixSteps = round(startSymbolInd * numCBPSS / 2);
metric = Inf(64, 1);
metric(1) = 0;

if prefixSteps > 0
    cb = double(codedBits(1:(2 * prefixSteps)) ~= 0);
    pairIdx = 2 * cb(1:2:end) + cb(2:2:end) + 1;
    for step = 1:prefixSteps
        c = pairIdx(step);
        metric = min(metric(prev0) + bCost0(:, c), metric(prev1) + bCost1(:, c));
    end
end

prefixMetric = metric;
end

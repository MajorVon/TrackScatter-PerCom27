function [tagBits, checksum] = pd_tag_region_decode(codedBits, prefixMetric, tagLen, ...
        nTbps, startSymbolInd, numCBPSS)
%PD_TAG_REGION_DECODE Tag-region-only two-hypothesis ACS & decision for PD.
%
% Starts from a fresh copy of prefixMetric inside each call and executes
% only the n tag blocks (tagLen * nTbps * numCBPSS coded bits) without
% re-running the untagged prefix.

arguments
    codedBits {mustBeNumericOrLogical}
    prefixMetric (64,1) double
    tagLen (1,1) double {mustBePositive,mustBeInteger}
    nTbps (1,1) double {mustBePositive,mustBeInteger}
    startSymbolInd (1,1) double {mustBeNonnegative,mustBeInteger}
    numCBPSS (1,1) double {mustBePositive,mustBeInteger}
end

lut = pd_acs_lut();
prev0 = lut.prev0;
prev1 = lut.prev1;
bCost0 = lut.bCost0;
bCost1 = lut.bCost1;

numSteps = floor(numel(codedBits) / 2);
stepsPerBlock = round(nTbps * numCBPSS / 2);
tagStartStep = round(startSymbolInd * numCBPSS / 2) + 1;
actualTagLen = min(tagLen, floor((numSteps - tagStartStep + 1) / stepsPerBlock));
if actualTagLen < 1
    tagBits = int8([]);
    checksum = 0;
    return;
end

tagBitStart = 2 * (tagStartStep - 1) + 1;
tagBitEnd = 2 * ((tagStartStep - 1) + actualTagLen * stepsPerBlock);
cbTag = double(codedBits(tagBitStart:tagBitEnd) ~= 0);
pairIdx = 2 * cbTag(1:2:end) + cbTag(2:2:end) + 1;
pairIdxFlip = 5 - pairIdx;

metric = prefixMetric;
tagBits = zeros(actualTagLen, 1, 'int8');
for k = 1:actualTagLen
    blockStart = (k - 1) * stepsPerBlock + 1;
    blockEnd = k * stepsPerBlock;
    metric0 = metric;
    metric1 = metric;
    for step = blockStart:blockEnd
        c0 = pairIdx(step);
        c1 = pairIdxFlip(step);
        metric0 = min(metric0(prev0) + bCost0(:, c0), metric0(prev1) + bCost1(:, c0));
        metric1 = min(metric1(prev0) + bCost0(:, c1), metric1(prev1) + bCost1(:, c1));
    end
    if min(metric1) <= min(metric0)
        tagBits(k) = 1;
        metric = metric1;
    else
        metric = metric0;
    end
end

checksum = sum(double(tagBits)) + min(metric);
end

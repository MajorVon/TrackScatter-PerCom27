function [tagBits, checksum] = pd_greedy_decode(codedBits, tagLen, ...
        nTbps, startSymbolInd, numCBPSS)
%PD_GREEDY_DECODE Decoder-only Pairwise Decode timing kernel.
%
% This is the greedy two-hypothesis BCC metric recursion used for the PD
% timing curve.  It uses a precomputed 64-state ACS predecessor & branch-cost
% LUT equivalent bit-for-bit to the scalar edge-table Viterbi recursion.

arguments
    codedBits {mustBeNumericOrLogical}
    tagLen (1,1) double {mustBePositive,mustBeInteger}
    nTbps (1,1) double {mustBePositive,mustBeInteger}
    startSymbolInd (1,1) double {mustBeNonnegative,mustBeInteger}
    numCBPSS (1,1) double {mustBePositive,mustBeInteger}
end

persistent lut
if isempty(lut)
    lut = buildAcsLut();
end

numSteps = floor(numel(codedBits) / 2);
stepsPerBlock = round(nTbps * numCBPSS / 2);
tagStartStep = round(startSymbolInd * numCBPSS / 2) + 1;
actualTagLen = min(tagLen, floor((numSteps - tagStartStep + 1) / stepsPerBlock));
if actualTagLen < 1
    tagBits = int8([]);
    checksum = 0;
    return;
end
neededCodedBits = 2 * ((tagStartStep - 1) + actualTagLen * stepsPerBlock);
cb = double(codedBits(1:neededCodedBits) ~= 0);
pairIdx = 2 * cb(1:2:end) + cb(2:2:end) + 1;
pairIdxFlip = 5 - pairIdx;

prev0 = lut.prev0;
prev1 = lut.prev1;
bCost0 = lut.bCost0;
bCost1 = lut.bCost1;

metric = Inf(64, 1);
metric(1) = 0;
for step = 1:(tagStartStep - 1)
    c = pairIdx(step);
    metric = min(metric(prev0) + bCost0(:, c), metric(prev1) + bCost1(:, c));
end

tagBits = zeros(actualTagLen, 1, 'int8');
for k = 1:actualTagLen
    blockStart = tagStartStep + (k - 1) * stepsPerBlock;
    blockEnd = blockStart + stepsPerBlock - 1;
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

function lut = buildAcsLut()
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

lut.prev0 = prev0;
lut.prev1 = prev1;
lut.bCost0 = bCost0;
lut.bCost1 = bCost1;
end

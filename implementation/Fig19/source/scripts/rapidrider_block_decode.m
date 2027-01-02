function [tagHat, metricNoFlip, metricFlip] = rapidrider_block_decode( ...
        referenceCoded, backscatterCoded, tagLength, startSymbolInd, numCBPS)
%RAPIDRIDER_BLOCK_DECODE Deinterleaving-twins blockwise coded-bit XOR.

if nargin < 4 || isempty(startSymbolInd)
    startSymbolInd = 13;
end
if nargin < 5 || isempty(numCBPS)
    numCBPS = 52;
end

tagOffset = startSymbolInd * numCBPS;
referenceCoded = int8(referenceCoded(:) ~= 0);
backscatterCoded = int8(backscatterCoded(:) ~= 0);
tagHat = zeros(tagLength, 1, 'int8');
metricNoFlip = zeros(tagLength, 1);
metricFlip = zeros(tagLength, 1);

for k = 1:tagLength
    idx = tagOffset + (k - 1) * numCBPS + (1:numCBPS);
    refBlock = referenceCoded(idx);
    bscBlock = backscatterCoded(idx);
    metricNoFlip(k) = sum(bscBlock ~= refBlock);
    metricFlip(k) = sum(bscBlock ~= (1 - refBlock));
    tagHat(k) = int8(metricFlip(k) < metricNoFlip(k));
end
end

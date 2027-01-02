function tag = compareTagBlocks(refMat, candMat, flipWinsOnTie)
%COMPARETAGBLOCKS Vectorized column-wise block comparison for tag decoding.
%
% Each column of refMat and candMat holds one tag block (e.g. 52 coded bits
% for R2D/RapidRider or 104 payload bits for FreeRider). Computes Hamming
% distances for the unflipped and inverted hypotheses across all n blocks
% in a single vectorized pass.

noFlip = sum(refMat ~= candMat, 1);
flip = sum(refMat ~= (1 - candMat), 1);
if nargin < 3 || flipWinsOnTie
    tag = int8(flip(:) <= noFlip(:));
else
    tag = int8(flip(:) < noFlip(:));
end
end

function [distances, tagBits, weights] = fig11_direct_payload_distances(rows, resultsDir, numTagBits)
if nargin < 3, numTagBits = 8; end
[distances, tagBits, weights] = fig11_payload_distances(rows, resultsDir, numTagBits, false);
end

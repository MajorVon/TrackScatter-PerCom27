function [seed, info] = recover_rapidrider_scrambler_seed(hardCodedBits)
%RECOVER_RAPIDRIDER_SCRAMBLER_SEED Recover the seed from untagged SERVICE.
%
% RapidRider leaves the initial symbols unmodified and recovers the
% backscatter receiver's scrambler seed. For every legal nonzero 7-bit
% seed, this function generates the 16 scrambled zero SERVICE bits, BCC
% encodes them, and selects the minimum-Hamming candidate against the first
% 32 received coded bits.

hardCodedBits = int8(hardCodedBits(:) ~= 0);
if numel(hardCodedBits) < 32
    error('RapidRider:ShortCodedStream', ...
        'At least 32 coded bits are required for seed recovery.');
end

persistent serviceCodebook
if isempty(serviceCodebook)
    serviceCodebook = zeros(127, 32, 'int8');
    for candidate = 1:127
        init = int8(dec2bin(candidate, 7).' - '0');
        scrambledService = int8(wlanScramble(zeros(16, 1), double(init)));
        serviceCodebook(candidate, :) = ...
            bcc80211_encode_rate_half(scrambledService).';
    end
end

distances = sum(serviceCodebook ~= hardCodedBits(1:32).', 2);
[bestDistance, seed] = min(distances);
sortedDistances = sort(distances);

info.bestDistance = double(bestDistance);
info.secondBestDistance = double(sortedDistances(2));
info.margin = double(sortedDistances(2) - sortedDistances(1));
info.tiedBest = sum(distances == bestDistance);
end

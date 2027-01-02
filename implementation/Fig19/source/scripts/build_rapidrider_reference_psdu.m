function [referenceCoded, referenceScrambled] = build_rapidrider_reference_psdu( ...
        referencePsduBits, scramblerSeed, startSymbolInd, tagLength, numCBPS)
%BUILD_RAPIDRIDER_REFERENCE_PSDU PSDU bits -> RapidRider coded reference.
%
% When tagLength is provided and the required prefix
% (startSymbolInd + tagLength) * (numCBPS / 2) fits within the
% 16 SERVICE + PSDU bits (without touching the BCC tail), scrambles and
% BCC-encodes only that necessary prefix from zero BCC state without adding
% an artificial tail. Otherwise falls back to full-packet terminated
% encoding (4108 coded bits for 254B PSDU).

if nargin < 3 || isempty(startSymbolInd)
    startSymbolInd = 13;
end
if nargin < 4
    tagLength = [];
end
if nargin < 5 || isempty(numCBPS)
    numCBPS = 52;
end

psduBits = int8(referencePsduBits(:) ~= 0);
numPsduBits = numel(psduBits);

if ~isempty(tagLength)
    prefixInputLen = (startSymbolInd + tagLength) * (numCBPS / 2);
    if prefixInputLen <= 16 + numPsduBits
        psduPrefixLen = prefixInputLen - 16;
        if psduPrefixLen < 0
            error('RapidRider:InvalidPrefixLen', ...
                'Prefix input length (%d) must be >= 16 SERVICE bits.', prefixInputLen);
        end
        rawInput = [zeros(16, 1, 'int8'); psduBits(1:psduPrefixLen)];
        init = double(dec2bin(double(scramblerSeed), 7).' - '0');
        scramblerSequence = int8(wlanScramble(zeros(prefixInputLen, 1), init));
        referenceScrambled = bitxor(rawInput, scramblerSequence);
        referenceCoded = bcc80211_encode_rate_half_native(referenceScrambled);
        return;
    end
end

numDataBits = 16 + numPsduBits + 6;
padBits = mod(-numDataBits, 26);
rawInput = [zeros(16, 1, 'int8'); psduBits; zeros(6 + padBits, 1, 'int8')];

init = double(dec2bin(double(scramblerSeed), 7).' - '0');
scramblerSequence = int8(wlanScramble(zeros(numel(rawInput), 1), init));
referenceScrambled = bitxor(rawInput, scramblerSequence);

% Keep the 6 BCC tail bits at 0 per 802.11 termination rule.
tailStart = 16 + numPsduBits + 1;
referenceScrambled(tailStart:tailStart+5) = 0;
referenceCoded = bcc80211_encode_rate_half_native(referenceScrambled);
end

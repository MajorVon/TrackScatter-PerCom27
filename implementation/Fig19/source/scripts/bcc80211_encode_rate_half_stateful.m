function [encoded, finalState] = bcc80211_encode_rate_half_stateful(bits, initState)
%BCC80211_ENCODE_RATE_HALF_STATEFUL Stateful native 802.11 BCC [133 171] encoder.
%
% Uses Communications Toolbox comm.ConvolutionalEncoder with
% poly2trellis(7, [133 171]), TerminationMethod='Truncated',
% InitialStateInputPort=true, and FinalStateOutputPort=true so callers can
% advance across a prefix once and then continue encoding only the tag
% region from the exact restored encoder state without cross-call pollution.

arguments
    bits {mustBeNumericOrLogical}
    initState (1,1) uint32 = uint32(0)
end

persistent enc
if isempty(enc)
    enc = comm.ConvolutionalEncoder( ...
        'TrellisStructure', poly2trellis(7, [133 171]), ...
        'TerminationMethod', 'Truncated', ...
        'InitialStateInputPort', true, ...
        'FinalStateOutputPort', true);
end

[encodedOut, finalState] = enc(double(bits(:) ~= 0), initState);
encoded = int8(encodedOut);
end

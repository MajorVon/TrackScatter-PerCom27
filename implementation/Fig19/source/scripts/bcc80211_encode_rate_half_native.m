function encoded = bcc80211_encode_rate_half_native(bits)
%BCC80211_ENCODE_RATE_HALF_NATIVE Native MATLAB 802.11 BCC [133 171] encoder.
%
% Uses Communications Toolbox comm.ConvolutionalEncoder with
% poly2trellis(7, [133 171]) and TerminationMethod='Truncated' so every
% call starts from the all-zero encoder state and outputs 2*numel(bits)
% rate-1/2 bits without appending tail bits. Verified bit-exact against the
% reference implementation bcc80211_encode_rate_half.

persistent enc
if isempty(enc)
    enc = comm.ConvolutionalEncoder( ...
        'TrellisStructure', poly2trellis(7, [133 171]), ...
        'TerminationMethod', 'Truncated');
end

encoded = int8(enc(double(bits(:) ~= 0)));
end

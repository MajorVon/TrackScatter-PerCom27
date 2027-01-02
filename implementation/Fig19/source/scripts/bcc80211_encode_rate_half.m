function encoded = bcc80211_encode_rate_half(bits)
%BCC80211_ENCODE_RATE_HALF 802.11 BCC mother code [133 171] (octal).

bits = int8(bits(:) ~= 0);
encoded = zeros(2 * numel(bits), 1, 'int8');
state = uint8(0);

for k = 1:numel(bits)
    input = uint8(bits(k));
    d1 = bitand(state, 1);
    d2 = bitand(bitshift(state, -1), 1);
    d4 = bitand(bitshift(state, -3), 1);
    d5 = bitand(bitshift(state, -4), 1);
    d6 = bitand(bitshift(state, -5), 1);

    encoded(2*k-1) = int8(mod(double(input + d1 + d2 + d4 + d5), 2));
    encoded(2*k) = int8(mod(double(input + d1 + d4 + d5 + d6), 2));
    state = bitand(uint8(bitshift(input, 5) + bitshift(state, -1)), 63);
end
end

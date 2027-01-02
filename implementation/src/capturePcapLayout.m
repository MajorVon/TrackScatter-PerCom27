function layout = capturePcapLayout(startSymbolInd, mcs)
% Coordinate contract for current non-QoS 24-byte-header MCS0 captures.
if nargin < 1, startSymbolInd = 13; end
if nargin < 2, mcs = 0; end
validateattributes(startSymbolInd, {'numeric'}, {'scalar','integer','nonnegative'});
assert(mcs == 0, 'capturePcapLayout:MCS', 'Current PCAP layout supports MCS0 only.');
layout.macHeaderBytes = 24;
layout.payloadBytes = 222;
layout.serviceBits = 16;
layout.ndbps = 26;
layout.ncbps = 52;
layout.startSymbolInd = startSymbolInd;
layout.directBitOffset = startSymbolInd * layout.ndbps - layout.serviceBits - layout.macHeaderBytes * 8;
assert(layout.directBitOffset >= 0, 'Tag window starts before the MAC body.');
layout.codedBitOffset = 2 * (layout.serviceBits + layout.directBitOffset);
layout.fullCodedBitOffset = startSymbolInd * layout.ncbps;
layout.referencePrefixInputs = layout.macHeaderBytes * 8;
end

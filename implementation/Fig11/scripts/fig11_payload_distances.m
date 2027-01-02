function [distances, tagBits, weights] = fig11_payload_distances(rows, resultsDir, numTagBits, reencoded)
% Vectorized linear-BCC distance calculation over actual payload modes.
validateattributes(numTagBits, {'numeric'}, {'scalar','integer','>=',1,'<=',32});
referenceTable=readtable(fullfile(resultsDir,'fig11_captured_reference.csv'),'TextType','string');
referenceHex=lower(char(referenceTable.payload_hex(1)));
assert(numel(referenceHex)==444 && all(strlength(rows.payload_hex)==444),'Expected 222-byte payloads');
hex=lower(char(rows.payload_hex));
assert(all((hex(:)>='0' & hex(:)<='9') | (hex(:)>='a' & hex(:)<='f')),'Invalid payload hex');
nibbles=uint8(hex)-uint8('0'); letters=hex>='a';
nibbles(letters)=uint8(hex(letters))-uint8('a')+10;
bytes=16*nibbles(:,1:2:end)+nibbles(:,2:2:end);
n=height(rows); bits=false(n,1776); referenceBits=false(1,1776);
referenceBytes=uint8(hex2dec(reshape(referenceHex,2,[]).'));
for bit=1:8
    bits(:,bit:8:end)=bitget(bytes,bit)~=0;
    referenceBits(bit:8:end)=bitget(referenceBytes,bit)~=0;
end
delta=xor(bits,referenceBits);
layout=capturePcapLayout(13,0);
if reencoded
    % BCC is linear: encode(candidate XOR reference) equals XOR of encodings.
    % The delays are exactly those of the original 64-state encoder recurrence.
    input=[false(n,16),delta];
    positions=layout.codedBitOffset/2+(1:numTagBits*26);
    coded=false(n,numTagBits*52);
    for branch=1:2
        if branch==1, delays=[0 2 3 5 6]; else, delays=[0 1 2 3 6]; end
        branchBits=false(n,numel(positions));
        for delay=delays, branchBits=xor(branchBits,input(:,positions-delay)); end
        coded(:,branch:2:end)=branchBits;
    end
    distances=reshape(sum(reshape(coded,n,52,numTagBits),2),n,numTagBits);
else
    indices=layout.directBitOffset+(1:numTagBits*26);
    distances=reshape(sum(reshape(delta(:,indices),n,26,numTagBits),2),n,numTagBits);
end
if isnumeric(rows.actual_vio)
    vio=uint32(rows.actual_vio);
else
    vio=uint32(hex2dec(erase(string(rows.actual_vio),'0x')));
end
tagBits=zeros(n,numTagBits);
for bit=1:numTagBits, tagBits(:,bit)=double(bitget(vio,bit)); end
weights=double(rows.count);
end

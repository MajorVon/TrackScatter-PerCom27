function [MCS,PSDULength,numRxSamples,validData] = helperInterpretHTSIG(recHTSIGBits,sr)
    validData = 1;
    rate = double(recHTSIGBits(1:7)');
    MCS = bin2dec(reverse(num2str(rate)));
    length = double(recHTSIGBits(9:24)');
    PSDULength = bin2dec(reverse(num2str(length)));
    
    try
        cfgHT = wlanHTConfig('MCS',MCS,'PSDULength',PSDULength);
        HTDataInd = wlanFieldIndices(cfgHT,'HT-Data');
        numRxSamples = double(HTDataInd(2))*sr/20e6;
    catch
        validData = 0;
        numRxSamples = [];
    end
end
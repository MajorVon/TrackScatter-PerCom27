function setup = simPrepare(cfg)
%SIMPREPARE Build static 802.11n HT-Mixed transmit waveform and receiver objects.
%
%   setup = simPrepare(cfg) prepares:
%     - cfgHT, txWaveform, ind, Ns, mpdu, CRCdetect, maxTagBits

    cfgHT = wlanHTConfig;
    cfgHT.ChannelBandwidth       = cfg.ChannelBandwidth;
    cfgHT.NumTransmitAntennas    = cfg.NumTransmitAntennas;
    cfgHT.NumSpaceTimeStreams    = cfg.NumSpaceTimeStreams;
    cfgHT.PSDULength             = cfg.PSDULength;
    cfgHT.MCS                    = cfg.MCS;
    cfgHT.ChannelCoding          = cfg.ChannelCoding;

    ind = wlanFieldIndices(cfgHT);
    fs  = wlanSampleRate(cfgHT);

    % Ns: single HT-Data OFDM symbol sample count
    % Must derive from cfgHT.GuardInterval; L-SIG always uses Long GI and
    % cannot serve as reference for HT-Data symbol length.
    numSTS = cfgHT.NumSpaceTimeStreams;
    [cfgOFDM, ~, ~] = wlan.internal.wlanGetOFDMConfig( ...
        cfgHT.ChannelBandwidth, cfgHT.GuardInterval, 'HT', numSTS);
    Ns = cfgOFDM.FFTLength + cfgOFDM.CyclicPrefixLength;

    txFrameCfg = wlanMACFrameConfig('FrameType', 'Data', 'FrameFormat', 'HT-Mixed');
    txMSDU = randi([0, 255], cfg.MSDULength, 1);
    mpdu = wlanMACFrame(txMSDU, txFrameCfg, 'OutputFormat', 'bits');
    txWaveform = wlanWaveformGenerator(mpdu, cfgHT, 'ScramblerInitialization', cfg.scramblerInitialization);

    mcsTable = wlan.internal.getRateTable(cfgHT);
    numSymbols = ceil((16 + 8*cfg.PSDULength + 6) / mcsTable.NDBPS);
    maxTagBits = floor((numSymbols - cfg.startSymbolInd - 2) / cfg.N_tbps);

    CRCdetect = comm.CRCDetector([32 26 23 22 16 12 11 10 8 7 5 4 2 1 0], ...
        'InitialConditions', 1, 'DirectMethod', true, 'FinalXOR', 1);

    setup.cfgHT = cfgHT;
    setup.ind = ind;
    setup.fs = fs;
    setup.Ns = Ns;
    setup.mpdu = mpdu;
    setup.txWaveform = txWaveform;
    setup.txMSDU = txMSDU;
    setup.CRCdetect = CRCdetect;
    setup.numSymbols = numSymbols;
    setup.maxTagBits = maxTagBits;
    setup.mcsTable = mcsTable;
    setup.signalPower = mean(abs(txWaveform).^2);
    setup.N_tbps = cfg.N_tbps;
    setup.startSymbolInd = cfg.startSymbolInd;
    setup.SNR = cfg.SNR;
    setup.tagData_len = cfg.tagData_len;
    setup.PSDULength = cfg.PSDULength;
    setup.scramblerInitialization = cfg.scramblerInitialization;
    setup.decoder = cfg.decoder;
    if isfield(cfg, 'receiverMode')
        setup.receiverMode = cfg.receiverMode;
    else
        setup.receiverMode = 'auto';
    end
end

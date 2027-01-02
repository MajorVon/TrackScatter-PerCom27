function cfg = BackscatterSimConfig()
%BackscatterSimConfig Return default 802.11n backscatter simulation configuration.
%
%   Decoders:
%     RecodeToDecode   - Dual-receiver COTS re-encoding Hamming comparison
%     PairwiseDecode   - Single-receiver dual-branch coding-domain BCC decoder
%     CrcEnu           - Single-receiver CRC-enumeration baseline
%     StandSoftDecoder - Standard soft-decision BCC Wi-Fi decoder
%
%   Default single-symbol modulation: N_tbps = 1, startSymbolInd = 13
%   (250-byte PSDU at MCS 0 yields 78 HT-Data symbols, up to 64 tag symbols).

    cfg.MSDULength = 222;                % bytes, MAC payload
    cfg.PSDULength = cfg.MSDULength + 28;% bytes, add MAC header(24B) + FCS(4B)
    cfg.scramblerInitialization = 93;    % Scrambler initial state
    cfg.SNR = 30;                        % dB, AWGN channel SNR
    cfg.numTrials = 100;                  % number of Monte Carlo trials
    cfg.tagData_len = 8;                % number of tag bits to decode
    cfg.N_tbps = 1;                      % OFDM symbols per tag bit
    cfg.startSymbolInd = 13;             % 0-based starting symbol index for tag modulation
    cfg.decoder = 'RecodeToDecode';           % 'RecodeToDecode' | 'PairwiseDecode' | 'CrcEnu' | 'StandSoftDecoder'
    cfg.receiverMode = 'auto';           % 'auto' | 'single' | 'RecodeToDecode'
    cfg.ChannelBandwidth = 'CBW20';      % 20 MHz channel bandwidth
    cfg.MCS = 0;                         % BPSK, rate 1/2
    cfg.ChannelCoding = 'BCC';           % BCC channel coding
    cfg.NumTransmitAntennas = 1;         % 1 transmit antenna
    cfg.NumSpaceTimeStreams = 1;         % 1 space-time stream
    cfg.PilotPhaseTracking = 'None';     % 'None' | 'PreEQ'
    cfg.enumerateTags = false;           % true: enumerate all 2^tagData_len combos
end

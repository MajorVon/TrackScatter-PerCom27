function rx = simTrial(setup, tagData, SNR)
%SIMTRIAL Execute one Monte Carlo trial of symbol-level OFDM backscatter.
%
%   rx = simTrial(setup, tagData, SNR) performs:
%     1. Symbol-level phase modulation according to tagData
%     2. AWGN channel impairment
%     3. Reference and backscatter baseband synchronization & equalization

    cfgHT = setup.cfgHT;
    ind   = setup.ind;
    Ns    = setup.Ns;
    txWaveform = setup.txWaveform;
    N_tbps = setup.N_tbps;
    startSymbolInd = setup.startSymbolInd;
    usePairReceiver = shouldUsePairReceiver(setup);

    if nargin < 3 || isempty(SNR)
        SNR = setup.SNR;
    end

    %% Backscatter Modulation
    backscatterWaveform = txWaveform;
    ptr = ind.HTData(1) + Ns * startSymbolInd;
    N_wnd = N_tbps * Ns;
    actualTagLen = length(tagData);
    for k = 1:actualTagLen
        if ptr + N_wnd > ind.HTData(2)
            break;
        end
        if tagData(k) == 1
            backscatterWaveform(ptr:ptr+N_wnd-1) = -backscatterWaveform(ptr:ptr+N_wnd-1);
        end
        ptr = ptr + N_wnd;
    end

    %% AWGN Channel
    noisePower = setup.signalPower / 10^(SNR/10);
    noiseScale = sqrt(noisePower/2);
    rxWaveformBsc = backscatterWaveform + noiseScale * ...
        (randn(size(backscatterWaveform)) + 1j*randn(size(backscatterWaveform)));

    %% Rx Baseband Processing
    rx.bsc = processReceiver(rxWaveformBsc, setup);
    if usePairReceiver
        rxWaveformRef = txWaveform + noiseScale * ...
            (randn(size(txWaveform)) + 1j*randn(size(txWaveform)));
        rx.ref = processReceiver(rxWaveformRef, setup);
    else
        rx.ref = emptyReceiver(cfgHT);
    end

    % Backward-compatible single-receiver fields point to the backscatter receiver.
    rx.pktDetectFail = rx.bsc.pktDetectFail;
    rx.htdata = rx.bsc.htdata;
    rx.chanEstHTLTF = rx.bsc.chanEstHTLTF;
    rx.nVarHT = rx.bsc.nVarHT;
    rx.cfgHT = cfgHT;
end

function tf = shouldUsePairReceiver(setup)

    if isfield(setup, 'receiverMode')
        mode = setup.receiverMode;
    else
        mode = 'auto';
    end

    if strcmpi(mode, 'RecodeToDecode')
        tf = true;
    elseif strcmpi(mode, 'single')
        tf = false;
    else
        tf = isfield(setup, 'decoder') && strcmp(setup.decoder, 'RecodeToDecode');
    end

end

function out = emptyReceiver(cfgHT)

    out.pktDetectFail = true;
    out.htdata = [];
    out.chanEstHTLTF = [];
    out.nVarHT = [];
    out.cfgHT = cfgHT;

end

function out = processReceiver(rxWaveform, setup)

    cfgHT = setup.cfgHT;
    ind = setup.ind;
    Ns = setup.Ns;

    pktOffset = wlanPacketDetect(rxWaveform, cfgHT.ChannelBandwidth);
    if isempty(pktOffset) || pktOffset < 0 || pktOffset + ind.HTData(2) > length(rxWaveform)
        out.pktDetectFail = true;
        out.htdata = [];
        out.chanEstHTLTF = [];
        out.nVarHT = [];
        out.cfgHT = cfgHT;
        return;
    end

    lstf = rxWaveform(pktOffset+(ind.LSTF(1):ind.LSTF(2)), :);
    coarseFreqOffset = wlanCoarseCFOEstimate(lstf, cfgHT.ChannelBandwidth);
    rxWaveform = helperFrequencyOffset(rxWaveform, setup.fs, -coarseFreqOffset);

    nonHT = rxWaveform(pktOffset+(ind.LSTF(1):ind.LSIG(2)), :);
    finePktOffset = wlanSymbolTimingEstimate(nonHT, cfgHT.ChannelBandwidth);
    pktOffset = pktOffset + finePktOffset;
    if isempty(pktOffset) || pktOffset < 0 || pktOffset + ind.HTData(2) > length(rxWaveform)
        out.pktDetectFail = true;
        out.htdata = [];
        out.chanEstHTLTF = [];
        out.nVarHT = [];
        out.cfgHT = cfgHT;
        return;
    end

    lltf = rxWaveform(pktOffset+(ind.LLTF(1):ind.LLTF(2)), :);
    fineFreqOffset = wlanFineCFOEstimate(lltf, cfgHT.ChannelBandwidth);
    rxWaveform = helperFrequencyOffset(rxWaveform, setup.fs, -fineFreqOffset);

    htltf = rxWaveform(pktOffset+(ind.HTLTF(1):ind.HTLTF(2)), :);
    htltfDemod = wlanHTLTFDemodulate(htltf, cfgHT);
    chanEstHTLTF = wlanHTLTFChannelEstimate(htltfDemod, cfgHT);

    htdata = rxWaveform(pktOffset+(ind.HTData(1):ind.HTData(2)), :);
    nVarHT = htNoiseEstimate(htdata, chanEstHTLTF, cfgHT);

    out.pktDetectFail = false;
    out.htdata = htdata;
    out.chanEstHTLTF = chanEstHTLTF;
    out.nVarHT = nVarHT;
    out.cfgHT = cfgHT;
end

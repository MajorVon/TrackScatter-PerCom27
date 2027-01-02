function results = process_fig20(figDir, capturesCsv, resultRoot)
figNumber=20;
% Raw capture -> packet observations -> count/time-weighted measurements.
% Input paths are relative to raw_data/. All output is under results/.
if nargin < 2 || isempty(capturesCsv), capturesCsv = fullfile(figDir,'scripts','captures.csv'); end
if nargin < 3 || isempty(resultRoot), resultRoot = fullfile(figDir,'results'); end
opts = detectImportOptions(capturesCsv,'TextType','string');
opts = setvartype(opts,opts.VariableNames,'string');
captures = readtable(capturesCsv,opts);
if isempty(captures)
    error('Prototype:MissingCaptures','No captures configured in %s. Collect PCAP/IQ and fill scripts/captures.csv.',figDir);
end
if numel(unique(captures.capture_id)) ~= height(captures)
    error('Prototype:CaptureId','capture_id must be unique.');
end
captureKeys=captures.file+"|"+captures.method+"|"+captures.interface;
assert(numel(unique(captureKeys))==height(captures),'The same file/method/interface must not be counted twice');
rawRoot = fullfile(figDir,'raw_data');
if ~isfolder(resultRoot), mkdir(resultRoot); end
scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir);
rows = struct([]);
% Preflight every capture before producing any results.
for k = 1:height(captures)
    c = captures(k,:);
    assert(~isempty(regexp(char(c.capture_id),'^[A-Za-z0-9_-]+$','once')),'Invalid capture_id');
    assert(ismember(c.method,["R2D","PD"]),'Unknown method');
    assert(ismember(c.kind,["pcap","sdr"]),'kind must be pcap or sdr');
    assert(~ismissing(c.interface) && strlength(c.interface)>0 && ~ismissing(c.scene) && strlength(c.scene)>0,'interface and scene are required');
    assert(~ismissing(c.truth_bits),'truth_bits is required');
    pcapMethods=["R2D"];
    assert(ismember(c.method,pcapMethods) == (c.kind=="pcap"),'Method/input mismatch');
    truth = char(c.truth_bits);
    assert(~isempty(truth) && all(ismember(truth,'01')),'truth_bits must explicitly specify transmitted bit order');
    numericNames = {'distance_m','covered_symbols','duration_sec','start_symbol','mcs','psdu_length','timing_repetitions'};
    for j = 1:numel(numericNames)
        value = str2double(c.(numericNames{j}));
        assert(isscalar(value) && isfinite(value) && value>=0,'Missing/invalid %s',numericNames{j});
    end
    assert(str2double(c.duration_sec)>0,'duration_sec must be the actual exposure, not the first/last received packet span');
    assert(str2double(c.start_symbol)==floor(str2double(c.start_symbol)),'start_symbol must be an integer');
    assert(str2double(c.covered_symbols)>=1 && mod(str2double(c.covered_symbols),1)==0,'Invalid covered_symbols');
    assert(str2double(c.timing_repetitions)>=1 && mod(str2double(c.timing_repetitions),1)==0,'Invalid timing_repetitions');
    if c.kind=="pcap"
        assert(str2double(c.mcs)==0 && str2double(c.start_symbol)==13 && ismember(str2double(c.psdu_length), [250, 254]),'Existing NIC payload layout supports MCS0, PSDU250/254, start=13 only');
    end
    assert(isfile(rawFile(rawRoot,c.file)),'Missing capture: %s',c.file);
    assert(isfile(rawFile(rawRoot,c.reference_file)),'Missing reference: %s',c.reference_file);
end
for k = 1:height(captures)
    c = captures(k,:); captureDir = fullfile(resultRoot,'captures',char(c.capture_id));
    if ~isfolder(captureDir), mkdir(captureDir); end
    file = rawFile(rawRoot,c.file); refFile = rawFile(rawRoot,c.reference_file);
    reference = string(regexprep(strtrim(fileread(refFile)),'[\s:]',''));
    assert(strlength(reference)==444 && ~isempty(regexp(char(reference),'^[0-9A-Fa-f]+$','once')),'Reference must be 222 bytes');
    truth = char(c.truth_bits); packetFile = fullfile(captureDir,'packets.csv');
    if c.kind=="pcap"
        tshark = localFindTshark();
        config = table2struct(c); config.file=file; config.reference_file=refFile; config.tshark=tshark;
        configPath = fullfile(captureDir,'capture_config.json');
        fid=fopen(configPath,'w'); assert(fid>=0); cleanup=onCleanup(@() fclose(fid));
        fprintf(fid,'%s',jsonencode(config)); clear cleanup;
        modesFile = fullfile(captureDir,'payload_modes.csv');
        command = sprintf('"%s" "%s" "%s" "%s" "%s"', localFindPython(), ...
            fullfile(scriptDir,'decode_pcap.py'),configPath,packetFile,modesFile);
        [status,message] = system(command);
        if status~=0, error('Prototype:PcapDecode','%s',message); end
        p = readtable(packetFile,'TextType','string');
        seconds = str2double(c.duration_sec);
        targetPackets = height(p);
    else
        cfg = phyConfig(c,reference);
        decoded=[];
        % Reuse completed, matching PD frontend outputs when only summary logic changes.
        if c.method=="PD"
            cached=dir(fullfile(captureDir,'decode_result_*.mat'));
            if ~isempty(cached)
                [~,latest]=max([cached.datenum]); saved=load(fullfile(cached(latest).folder,cached(latest).name),'result');
                previous=saved.result;
                sourceInfo=dir(file);
                if isfield(previous.summary,'capture_config') && isequaln(previous.summary.capture_config,cfg) && ...
                        isfield(previous.summary,'source_bytes') && previous.summary.source_bytes==sourceInfo.bytes && ...
                        isfield(previous.summary,'source_datenum') && previous.summary.source_datenum==sourceInfo.datenum && ...
                        string(previous.summary.iqFile)==string(file) && ...
                        string(previous.summary.tagTruth)==string(truth) && previous.summary.startSymbolInd==cfg.startSymbolInd && ...
                        all(previous.packets.mcs==cfg.expectedMCS) && all(previous.packets.psduLength==cfg.expectedPSDULength)
                    decoded=previous;
                    fprintf('Using completed PD capture: %s\n',c.capture_id);
                end
            end
        end
        if isempty(decoded)
            decoderMex=fullfile(fileparts(figDir),'src','mex');
            if isfolder(decoderMex), addpath(decoderMex); end
            decoded = decode_fig20_sdr(file,cfg,'TagTruth',truth,'StartSymbolInd',cfg.startSymbolInd, ...
                'ExpectedMCS',cfg.expectedMCS,'ExpectedPSDULength',cfg.expectedPSDULength, ...
                'SaveEvidence',true, ...
                'UseMexPacketDetect',exist('packet_detect_first_mex','file')==3, ...
                'OutputDirectory',captureDir);
        end
        p = decoded.packets;
        valid = p.hardOk;
        p = table(p.packetIndex(valid),p.hardBits(valid),p.hardErrors(valid), ...
            repmat(numel(truth),nnz(valid),1),p.decode_time_s(valid), ...
            'VariableNames',{'packet_index','decoded_bits','error_bits','total_bits','decode_time_s'});
        writetable(p,packetFile);
        seconds = decoded.summary.durationSec;
        targetPackets = decoded.summary.stats.target;
        assert(abs(seconds-str2double(c.duration_sec))<=max(1e-6,1e-4*seconds),'Configured duration differs from IQ sample duration');
    end
    assert(height(p)>0,'No complete decoded packets found in capture.');
    assert(all(p.total_bits==numel(truth)) && all(isfinite(p.error_bits)),'Invalid decoder output');
    decodedPackets=height(p);
    if ismember('crc_pass',p.Properties.VariableNames), decodedPackets=sum(p.crc_pass~=0); end
    successful = sum(p.error_bits==0);
    errors = sum(p.error_bits); bits = sum(p.total_bits);
    rows(k).method = c.method; rows(k).scene = c.scene;
    rows(k).distance_m = str2double(c.distance_m);
    rows(k).covered_symbols = str2double(c.covered_symbols);
    rows(k).tag_bits = numel(truth); rows(k).interface = c.interface;
    rows(k).error_bits = errors; rows(k).total_bits = bits;
    rows(k).target_packets = targetPackets;
    rows(k).decoded_packets = decodedPackets; rows(k).correct_packets = successful;
    rows(k).duration_sec = seconds; rows(k).correct_bits = successful*numel(truth);
    rows(k).timing_sum_sec = sum(p.decode_time_s);
    rows(k).ber = errors/bits;
    rows(k).throughput_kbps = successful*numel(truth)/seconds/1000;
    rows(k).decode_time_s = mean(p.decode_time_s);
    if c.kind=="pcap", rows(k).timing_scope="payload encoding and tag decision"; else, rows(k).timing_scope="coded-bit tag decoder; excludes SDR frontend"; end
    rows(k).capture_id = c.capture_id; rows(k).source_file = c.file;
    fprintf('  -> [%2d/%2d] %-12s | %-4s %2gm | %-6s | pkts: %4d | BER: %.4e | throughput: %6.1f kbps\n', ...
        k, height(captures), c.method, c.scene, str2double(c.distance_m), c.interface, ...
        targetPackets, rows(k).ber, rows(k).throughput_kbps);
end
measurements = struct2table(rows);
% Aggregate packet counts and exposure across captures.
keys = {'method','scene','distance_m','covered_symbols','tag_bits','interface','timing_scope'};
[group,measured] = findgroups(measurements(:,keys));
fields = {'error_bits','total_bits','target_packets','decoded_packets','correct_packets','duration_sec','correct_bits','timing_sum_sec'};
for j=1:numel(fields)
    measured.(fields{j}) = splitapply(@sum,measurements.(fields{j}),group);
end
measured.ber = measured.error_bits./measured.total_bits;
measured.throughput_kbps = measured.correct_bits./measured.duration_sec/1000;
measured.decode_time_s = measured.timing_sum_sec./measured.decoded_packets;

if figNumber==20
    addpath(fullfile(figDir,'scripts'));
    [measurements,measured]=apply_fig20_throughput(measurements,measured);
end
writetable(measurements,fullfile(resultRoot,sprintf('fig%d_capture_statistics.csv',figNumber)));
writetable(measured,fullfile(resultRoot,sprintf('fig%d_measured.csv',figNumber)));
results=measured;
writetable(make_plot_data(measured),fullfile(resultRoot,'fig20_plot_data.csv'));
fprintf('Saved actual capture statistics: %s\n',resultRoot);
end

function path = rawFile(root,relative)
assert(~ismissing(relative) && strlength(relative)>0,'Missing raw_data path');
base=char(java.io.File(root).getCanonicalPath());
path=char(java.io.File(fullfile(root,char(relative))).getCanonicalPath());
assert(startsWith(lower(path),[lower(base) filesep]),'Capture/reference paths must stay inside this figure raw_data/');
end

function cfg = phyConfig(c,reference)
cfg = struct('method',char(c.method),'referenceHex',char(reference), ...
    'mode',sprintf('r%d',str2double(c.covered_symbols)), ...
    'timing_repetitions',str2double(c.timing_repetitions),'N_tbps',str2double(c.covered_symbols), ...
    'startSymbolInd',str2double(c.start_symbol),'expectedMCS',str2double(c.mcs), ...
    'expectedPSDULength',str2double(c.psdu_length),'tagBitsText',char(c.truth_bits), ...
    'channelBandwidth','CBW20','guardInterval','Long','frameDurationSec',0.05, ...
    'overlapDurationSec',0.01,'packetDetectThreshold',0.8,'maxCandidatesPerFrame',200);
end

function [captures,summary]=apply_fig20_throughput(captures,summary)
% Normalize capture rates using the calibrated reference baseline.
scriptDir=fileparts(mfilename('fullpath'));
baselines=readtable(fullfile(scriptDir,'throughput_baselines.csv'),'TextType','string');
captures=normalize_rates(captures,baselines); summary=normalize_rates(summary,baselines);
end

function t=normalize_rates(t,baselines)
t.capture_rate_pps=t.target_packets./t.duration_sec;
t.baseline_rate_pps=nan(height(t),1); t.relative_capture_rate=nan(height(t),1);
for k=1:height(t)
    ref=baselines(baselines.method==t.method(k),:);
    assert(height(ref)==1 && isfinite(ref.reference_rate_pps) && ref.reference_rate_pps>0,'Missing/invalid throughput baseline reference');
    t.baseline_rate_pps(k)=ref.reference_rate_pps;
    t.relative_capture_rate(k)=t.capture_rate_pps(k)/ref.reference_rate_pps;
    t.throughput_kbps(k)=ref.base_kbps*t.relative_capture_rate(k);
end
end

function data=make_plot_data(t)
axisValues=[0.1;0.2;0.3]; methods=["R2D","PD"];
data=table(axisValues,nan(3,1),nan(3,1),nan(3,1),nan(3,1),'VariableNames',{'distance_m','r2d_throughput_kbps','pd_throughput_kbps','r2d_ber','pd_ber'});
for k=1:2
    for j=1:numel(axisValues)
        rows=t(t.method==methods(k) & abs(t.distance_m-axisValues(j))<1e-9,:);
        assert(height(rows)<=1,'Configure one receiver/condition per method and position');
        if isempty(rows), continue; end
        prefix='r2d'; if k==2, prefix='pd'; end
        data.([prefix '_ber'])(j)=rows.ber;
            data.([prefix '_throughput_kbps'])(j)=rows.throughput_kbps;
    end
end
end

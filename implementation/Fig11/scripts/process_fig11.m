function results = process_fig11(figDir, capturesCsv, resultRoot)
% Fig11 PCAP -> payload modes -> Hamming PMFs and threshold-sweep BER.
% No fixed decision threshold is required for the Fig11 threshold sweep.
if nargin < 2 || isempty(capturesCsv), capturesCsv=fullfile(figDir,'scripts','captures.csv'); end
if nargin < 3 || isempty(resultRoot), resultRoot=fullfile(figDir,'results'); end
fid=fopen(capturesCsv,'r'); assert(fid>=0,'Cannot open capture configuration');
header=fgetl(fid); fclose(fid);
columnCount=numel(strsplit(header,','));
% Explicit CSV header and string columns preserve 32-bit truth and leading zeros.
captures=readtable(capturesCsv,'Delimiter',',','ReadVariableNames',true, ...
    'VariableNamingRule','preserve','TextType','string', ...
    'Format',repmat('%s',1,columnCount));
if isempty(captures)
    fprintf('No configured Fig11 captures in %s.\n',capturesCsv);
    results=table(); return;
end
assert(numel(unique(captures.capture_id))==height(captures),'capture_id must be unique');
assert(numel(unique(captures.file))==height(captures),'Do not count a capture file twice');
rawRoot=fullfile(figDir,'raw_data');
scriptDir=fileparts(mfilename('fullpath'));
% Validate all inputs before writing processed results.
referenceHex=""; receiver="";
for k=1:height(captures)
    c=captures(k,:);
    assert(~isempty(regexp(char(c.capture_id),'^[A-Za-z0-9_-]+$','once')),'Invalid capture_id');
    assert(c.kind=="pcap" && c.method=="R2D",'Fig11 requires R2D PCAP');
    truth=char(c.truth_bits);
    assert(numel(truth)>=1 && numel(truth)<=32 && all(ismember(truth,'01')),'Fig11 requires 1 to 32 chronological truth bits');
    assert(str2double(c.covered_symbols)==1 && str2double(c.start_symbol)==13 && str2double(c.mcs)==0,'Fig11 requires r1, start=13, MCS0');
    assert(ismember(str2double(c.psdu_length),[250 254]),'Unsupported PSDU length');
    assert(str2double(c.duration_sec)>0 && isfinite(str2double(c.duration_sec)),'Invalid exposure');
    assert(str2double(c.timing_repetitions)>=1 && mod(str2double(c.timing_repetitions),1)==0,'Invalid timing repetitions');
    assert(~ismissing(c.interface) && strlength(c.interface)>0,'Receiver required');
    assert(isfile(rawFile(rawRoot,c.file)),'Missing capture');
    reference=string(regexprep(strtrim(fileread(rawFile(rawRoot,c.reference_file))),'[\s:]',''));
    assert(strlength(reference)==444 && ~isempty(regexp(char(reference),'^[0-9A-Fa-f]+$','once')),'Reference must be 222 bytes');
    if referenceHex=="", referenceHex=reference; receiver=c.interface; end
    assert(referenceHex==reference && receiver==c.interface,'Use one reference and receiver per Fig11 run');
end
if ~isfolder(resultRoot), mkdir(resultRoot); end
payloadModes=table(); rows=struct([]);
for k=1:height(captures)
    c=captures(k,:);
    captureDir=fullfile(resultRoot,'captures',char(c.capture_id));
    if ~isfolder(captureDir), mkdir(captureDir); end
    config=table2struct(c);
    config.file=rawFile(rawRoot,c.file);
    config.reference_file=rawFile(rawRoot,c.reference_file);
    configPath=fullfile(captureDir,'capture_config.json');
    fid=fopen(configPath,'w'); assert(fid>=0); cleanup=onCleanup(@() fclose(fid));
    fprintf(fid,'%s',jsonencode(config)); clear cleanup;
    packetFile=fullfile(captureDir,'packets.csv');
    modesFile=fullfile(captureDir,'payload_modes.csv');
    if ismember('payload_modes_file', captures.Properties.VariableNames) && ~ismissing(c.payload_modes_file) && strlength(c.payload_modes_file)>0
        modes=readtable(rawFile(figDir,c.payload_modes_file),'TextType','string');
        modes=modes(modes.interface==c.interface,:);
        expectedVio=sum((char(c.truth_bits)-'0').*2.^(0:strlength(c.truth_bits)-1));
        if isnumeric(modes.actual_vio), observedVio=double(modes.actual_vio);
        else, observedVio=hex2dec(erase(string(modes.actual_vio),'0x')); end
        assert(~isempty(modes) && all(observedVio==expectedVio),'Payload VIO does not match configured truth');
        assert(all(strlength(modes.payload_hex)==444) && all(modes.count>0 & modes.count==floor(modes.count)),'Invalid payload modes');
        writetable(modes,modesFile);
    else
    command=sprintf('"%s" "%s" "%s" "%s" "%s"',localFindPython(),fullfile(scriptDir,'decode_pcap.py'),configPath,packetFile,modesFile);
    [status,message]=system(command);
    if status~=0, error('Fig11:PcapDecode','%s',message); end
    modes=readtable(modesFile,'TextType','string');
    end
    assert(~isempty(modes) && all(modes.count>0),'No complete target payloads');
    payloadModes=[payloadModes;modes]; %#ok<AGROW>
    rows(k).capture_id=c.capture_id;
    rows(k).source_file=c.file;
    rows(k).truth_bits=c.truth_bits;
    rows(k).interface=c.interface;
    rows(k).duration_sec=str2double(c.duration_sec);
    rows(k).target_packets=sum(modes.count);
    rows(k).unique_payloads=height(modes);
    fprintf('Fig11 %s: %d target packets, %d payload modes.\n',c.capture_id,sum(modes.count),height(modes));
end
writetable(struct2table(rows),fullfile(resultRoot,'fig11_capture_statistics.csv'));
writetable(payloadModes,fullfile(resultRoot,'fig11_captured_payload_modes.csv'));
writetable(table(referenceHex,'VariableNames',{'payload_hex'}),fullfile(resultRoot,'fig11_captured_reference.csv'));
tagLengths=strlength(captures.truth_bits);
assert(numel(unique(tagLengths))==1,'Use one tag length per Fig11 run');
results=build_fig11_statistics(resultRoot,tagLengths(1));
end

function path = rawFile(root,relative)
assert(~ismissing(relative) && strlength(relative)>0,'Missing raw_data path');
base=char(java.io.File(root).getCanonicalPath());
path=char(java.io.File(fullfile(root,char(relative))).getCanonicalPath());
assert(startsWith(lower(path),[lower(base) filesep]),'Capture/reference paths must stay inside this figure raw_data/');
end

function results = build_fig11_statistics(resultsDir,numTagBits)
%RUN_FIG11 Generate weighted Hamming PMFs and BER threshold data for Fig. 11.
% Inputs are generated from the configured PCAP captures by process_fig11.
rows = loadPayloadModes(resultsDir);

[distances, tagBits, weights] = fig11_direct_payload_distances(rows, resultsDir, numTagBits);
results.a = savePanelData(resultsDir, 'a', distances, tagBits, weights, 26);
[distances, tagBits, weights] = fig11_reencoded_distances(rows, resultsDir, numTagBits);
results.b = savePanelData(resultsDir, 'b', distances, tagBits, weights, 52);
fprintf('Saved Fig11 data to %s\n', resultsDir);
end

function result = savePanelData(resultsDir, panel, distances, tagBits, weights, maxDistance)
weightMatrix = repmat(weights, 1, size(tagBits, 2));
distanceValues = (0:maxDistance).';
counts0 = zeros(maxDistance + 1, 1);
counts1 = zeros(maxDistance + 1, 1);
for k = 0:maxDistance
    counts0(k + 1) = sum(weightMatrix(tagBits == 0 & distances == k));
    counts1(k + 1) = sum(weightMatrix(tagBits == 1 & distances == k));
end
assert(sum(counts0)>0 && sum(counts1)>0,'Fig11 requires actual observations of both tag bit values');
pmf0 = counts0 / sum(counts0);
pmf1 = counts1 / sum(counts1);
distributionData = table(distanceValues, counts0, counts1, pmf0, pmf1, ...
    'VariableNames', {'hamming_distance','tagbit0_count','tagbit1_count', ...
    'tagbit0_probability','tagbit1_probability'});
writetable(distributionData, fullfile(resultsDir, ...
    sprintf('fig11%s_distribution_data.csv', panel)));

thresholds = (0:maxDistance).';
berOverall = zeros(size(thresholds));
for i = 1:numel(thresholds)
    decoded = distances >= thresholds(i);
    errors = double(decoded ~= tagBits);
    berOverall(i) = sum(errors .* weightMatrix, 'all') / sum(weightMatrix, 'all');
end
berData = table(thresholds, berOverall, ...
    'VariableNames', {'hamming_threshold','overall_ber'});
writetable(berData, fullfile(resultsDir, sprintf('fig11%s_ber_data.csv', panel)));
result = struct('distribution', distributionData, 'ber', berData);
end

function rows = loadPayloadModes(resultsDir)
% Load payload observations from the explicitly configured receiver.

sourcePath = fullfile(resultsDir, 'fig11_captured_payload_modes.csv');

if ~isfile(sourcePath)
    error('Cannot find source data: %s', sourcePath);
end

rows = readtable(sourcePath, 'TextType', 'string');

if isempty(rows)
    error('No captured rows found in %s.', sourcePath);
end

fprintf('Loaded %d captured payload modes from %s\n', height(rows), sourcePath);
end


function [flag, tagHat, info] = twoferV0HardDecode(rxPSDU, tagLen, N_tbps, crcDetector)
%TWOFERV0HARDDECODE Adapted TwoferScatter v0 hard-decision candidate enumeration + CRC kernel.
%
% Preserves the exact search tree, repair pattern tables (table_1..table_5),
% unitInd = tagInd + 6 offset, and CRC-32 polynomial/parameters from
% source/twoferscatter_v0/Simulation_hard_BF.m (printBin), without globals
% or console printing inside the timed path.

arguments
    rxPSDU {mustBeNumericOrLogical}
    tagLen (1,1) double {mustBePositive, mustBeInteger}
    N_tbps (1,1) double {mustBePositive, mustBeInteger} = 2
    crcDetector = []
end

persistent defaultCrcDetector repairTables
if isempty(defaultCrcDetector)
    defaultCrcDetector = comm.CRCDetector( ...
        [32 26 23 22 16 12 11 10 8 7 5 4 2 1 0], ...
        'InitialConditions', 1, 'DirectMethod', true, 'FinalXOR', 1);
end
if isempty(repairTables)
    repairTables = { ...
        [1:10, 13], ...
        1:10, ...
        [1, 2, 3, 4], ...
        [1, 2, 4], ...
        [3, 4]};
end

if isempty(crcDetector)
    crcDetector = defaultCrcDetector;
end

N_bps = N_tbps * 26;
payload = int8(rxPSDU(:) ~= 0);
tagData = zeros(tagLen, 1);

[flag, tagOut, crcChecks] = searchTree(tagData, payload, 1, N_bps, repairTables, crcDetector);
tagHat = int8(tagOut(:));
info = struct('crcChecks', crcChecks, 'N_bps', N_bps);
end

function [flag, tagData, crcChecks] = searchTree(tagData, payload, tagInd, N_bps, tbl, crcDetector)
flag = false;
crcChecks = 0;
unitInd = tagInd + 6;
payloadInd = (unitInd - 1) * N_bps;

if tagInd > length(tagData)
    if tagInd == length(tagData) + 1 && tagData(tagInd - 1) == 1
        for k = 1:numel(tbl)
            payloadTry = payload;
            idx = payloadInd + tbl{k};
            payloadTry(idx) = int8(not(payloadTry(idx)));
            [flag, tagData, subChecks] = searchTree( ...
                tagData, payloadTry, tagInd + 1, N_bps, tbl, crcDetector);
            crcChecks = crcChecks + subChecks;
            if flag
                return;
            end
        end
    else
        [~, err] = crcDetector(double(payload));
        crcChecks = 1;
        flag = ~err;
    end
    return;
elseif tagInd == 1
    % Candidate bit 0: no tag modulation, no initial repair.
    tagData(tagInd) = 0;
    [flag, tagData, subChecks] = searchTree( ...
        tagData, payload, tagInd + 1, N_bps, tbl, crcDetector);
    crcChecks = crcChecks + subChecks;
    if flag
        return;
    end

    % Candidate bit 1: invert block and try each repair pattern.
    tagData(tagInd) = 1;
    modIdx = payloadInd + (1:N_bps);
    for k = 1:numel(tbl)
        payloadTry = payload;
        payloadTry(modIdx) = int8(not(payloadTry(modIdx)));
        fixIdx = payloadInd + tbl{k};
        payloadTry(fixIdx) = int8(not(payloadTry(fixIdx)));
        [flag, tagData, subChecks] = searchTree( ...
            tagData, payloadTry, tagInd + 1, N_bps, tbl, crcDetector);
        crcChecks = crcChecks + subChecks;
        if flag
            return;
        end
    end
else
    % Candidate bit 0
    tagData(tagInd) = 0;
    if tagData(tagInd - 1) == 0
        [flag, tagData, subChecks] = searchTree( ...
            tagData, payload, tagInd + 1, N_bps, tbl, crcDetector);
        crcChecks = crcChecks + subChecks;
        if flag
            return;
        end
    else
        for k = 1:numel(tbl)
            payloadTry = payload;
            fixIdx = payloadInd + tbl{k};
            payloadTry(fixIdx) = int8(not(payloadTry(fixIdx)));
            [flag, tagData, subChecks] = searchTree( ...
                tagData, payloadTry, tagInd + 1, N_bps, tbl, crcDetector);
            crcChecks = crcChecks + subChecks;
            if flag
                return;
            end
        end
    end

    % Candidate bit 1
    tagData(tagInd) = 1;
    modIdx = payloadInd + (1:N_bps);
    if tagData(tagInd - 1) == 0
        for k = 1:numel(tbl)
            payloadTry = payload;
            payloadTry(modIdx) = int8(not(payloadTry(modIdx)));
            fixIdx = payloadInd + tbl{k};
            payloadTry(fixIdx) = int8(not(payloadTry(fixIdx)));
            [flag, tagData, subChecks] = searchTree( ...
                tagData, payloadTry, tagInd + 1, N_bps, tbl, crcDetector);
            crcChecks = crcChecks + subChecks;
            if flag
                return;
            end
        end
    else
        payloadTry = payload;
        payloadTry(modIdx) = int8(not(payloadTry(modIdx)));
        [flag, tagData, subChecks] = searchTree( ...
            tagData, payloadTry, tagInd + 1, N_bps, tbl, crcDetector);
        crcChecks = crcChecks + subChecks;
        if flag
            return;
        end
    end
end
end

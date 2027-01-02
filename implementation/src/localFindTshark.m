function tsharkPath = localFindTshark()
%LOCALFINDTSHARK Locate the Wireshark tshark CLI executable across Windows and Linux.

    envVal = getenv('TSHARK_BIN');
    if ~isempty(envVal) && isfile(envVal)
        tsharkPath = envVal;
        return;
    end

    if ispc
        [st, out] = system('where tshark 2>nul');
    else
        [st, out] = system('which tshark 2>/dev/null');
    end
    if st == 0
        lines = splitlines(strtrim(out));
        if ~isempty(lines) && isfile(strtrim(lines{1}))
            tsharkPath = strtrim(lines{1});
            return;
        end
    end

    candidates = {
        'C:\Program Files\Wireshark\tshark.exe', ...
        'D:\Program Files\Wireshark\tshark.exe', ...
        'C:\Program Files (x86)\Wireshark\tshark.exe', ...
        fullfile(getenv('LOCALAPPDATA'), 'Programs', 'Wireshark', 'tshark.exe'), ...
        '/usr/local/bin/tshark', ...
        '/usr/bin/tshark'
    };

    for i = 1:numel(candidates)
        if ~isempty(candidates{i}) && isfile(candidates{i})
            tsharkPath = candidates{i};
            return;
        end
    end

    error('TrackScatter:MissingTshark', ...
        'Could not locate tshark. Install Wireshark/tshark or set TSHARK_BIN environment variable.');
end

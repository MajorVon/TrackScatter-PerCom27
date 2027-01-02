function pyPath = localFindPython()
%LOCALFINDPYTHON Locate a working console Python 3 interpreter across Windows, Linux, and macOS.

    envVal = getenv('PYTHON_BIN');
    if ~isempty(envVal) && isfile(envVal)
        pyPath = preferConsolePython(envVal);
        return;
    end

    % Try MATLAB pyenv first if configured (avoid GUI-only pythonw.exe)
    try
        pe = pyenv;
        if strlength(pe.Executable) > 0 && isfile(pe.Executable)
            cand = preferConsolePython(char(pe.Executable));
            if isWorkingPython3(cand)
                pyPath = cand;
                return;
            end
        end
    catch
    end

    cmds = {'python3', 'python'};
    for i = 1:numel(cmds)
        if ispc
            [st, out] = system(sprintf('where %s 2>nul', cmds{i}));
        else
            [st, out] = system(sprintf('which %s 2>/dev/null', cmds{i}));
        end
        if st == 0
            lines = splitlines(strtrim(out));
            for j = 1:numel(lines)
                cand = strtrim(lines{j});
                if isfile(cand) && ~contains(lower(cand), 'windowsapps\python.exe')
                    cand = preferConsolePython(cand);
                    if isWorkingPython3(cand)
                        pyPath = cand;
                        return;
                    end
                end
            end
        end
    end

    if ispc
        % Try Windows Python launcher (py -3)
        [pst, pout] = system('py -3 -c "import sys; print(sys.executable)" 2>nul');
        if pst == 0
            lines = splitlines(strtrim(pout));
            if ~isempty(lines)
                cand = preferConsolePython(strtrim(lines{end}));
                if isWorkingPython3(cand)
                    pyPath = cand;
                    return;
                end
            end
        end

        winCandidates = {};
        localApp = getenv('LOCALAPPDATA');
        if ~isempty(localApp)
            d = dir(fullfile(localApp, 'Programs', 'Python', 'Python3*', 'python.exe'));
            for k = numel(d):-1:1
                winCandidates{end+1} = fullfile(d(k).folder, d(k).name); %#ok<AGROW>
            end
        end
        pfRoots = {'C:\Program Files', 'C:\'};
        for r = 1:numel(pfRoots)
            d = dir(fullfile(pfRoots{r}, 'Python3*', 'python.exe'));
            for k = numel(d):-1:1
                winCandidates{end+1} = fullfile(d(k).folder, d(k).name); %#ok<AGROW>
            end
        end
        wa = dir('C:\Program Files\WindowsApps\PythonSoftwareFoundation.Python.3*\python.exe');
        for k = numel(wa):-1:1
            winCandidates{end+1} = fullfile(wa(k).folder, wa(k).name); %#ok<AGROW>
        end
        for i = 1:numel(winCandidates)
            if isWorkingPython3(winCandidates{i})
                pyPath = winCandidates{i};
                return;
            end
        end
    end

    error('TrackScatter:MissingPython', ...
        'Could not locate Python 3. Ensure python3/python is on PATH or set PYTHON_BIN.');
end

function out = preferConsolePython(cand)
    out = cand;
    if ispc
        [folder, name, ext] = fileparts(cand);
        if strcmpi([name ext], 'pythonw.exe')
            consoleCand = fullfile(folder, 'python.exe');
            if isfile(consoleCand)
                out = consoleCand;
            end
        end
    end
end

function tf = isWorkingPython3(cand)
    tf = false;
    if isempty(cand) || ~isfile(cand)
        return;
    end
    if ispc
        redir = '2>nul';
    else
        redir = '2>/dev/null';
    end
    [vst, ~] = system(sprintf('"%s" -c "import sys; assert sys.version_info[0]>=3" %s', cand, redir));
    tf = (vst == 0);
end

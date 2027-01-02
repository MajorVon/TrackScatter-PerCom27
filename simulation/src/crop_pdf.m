function crop_pdf(pdfPath)
%CROP_PDF Trim PDF whitespace with a 1 bp safety margin when pdfcrop is available.
%   Falls back gracefully (keeps the vector PDF as-is) if pdfcrop/Perl is not installed.

pdfPath = char(pdfPath);
if ~isfile(pdfPath)
    return;
end

temporaryPdf = [tempname(fileparts(pdfPath)) '.pdf'];

originalPath = getenv('PATH');
restorePath = onCleanup(@() setenv('PATH', originalPath));
if ispc
    perlCandidates = { ...
        'C:/Program Files/Git/usr/bin', ...
        'D:/Program Files/Git/usr/bin', ...
        'C:/Strawberry/perl/bin'};
    for i = 1:numel(perlCandidates)
        if isfile(fullfile(perlCandidates{i}, 'perl.exe'))
            setenv('PATH', [perlCandidates{i} pathsep originalPath]);
            break;
        end
    end
end

command = sprintf('pdfcrop --quiet --hires --margins 1 "%s" "%s"', ...
    pdfPath, temporaryPdf);
[status, ~] = system(command);
if status == 0 && isfile(temporaryPdf)
    movefile(temporaryPdf, pdfPath, 'f');
else
    if isfile(temporaryPdf)
        delete(temporaryPdf);
    end
    fprintf('  [crop_pdf] pdfcrop unavailable or skipped; retained uncropped vector PDF: %s\n', pdfPath);
end
end

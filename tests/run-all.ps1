# Run every *.Tests.ps1 in a fresh process. Exit 1 if any fail.
$failed = 0
foreach ($t in Get-ChildItem (Join-Path $PSScriptRoot '*.Tests.ps1')) {
    Write-Host "== $($t.Name)" -ForegroundColor Cyan
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $t.FullName
    if ($LASTEXITCODE -ne 0) { $failed++ }
}
if ($failed) { Write-Host "$failed test file(s) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All test files passed' -ForegroundColor Green

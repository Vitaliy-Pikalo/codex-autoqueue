# Minimal assertion helpers so tests run on a stock Windows box (no Pester needed).
$script:Failures = 0
$script:Passes = 0

function Assert-Equal($Expected, $Actual, [string]$Name) {
    if ($Expected -eq $Actual) { $script:Passes++; Write-Host "  PASS $Name" -ForegroundColor Green }
    else { $script:Failures++; Write-Host "  FAIL $Name (expected '$Expected', got '$Actual')" -ForegroundColor Red }
}

function Assert-Throws([scriptblock]$Block, [string]$Name) {
    try { & $Block; $script:Failures++; Write-Host "  FAIL $Name (no exception)" -ForegroundColor Red }
    catch { $script:Passes++; Write-Host "  PASS $Name" -ForegroundColor Green }
}

function New-TestDir {
    $d = Join-Path $PSScriptRoot ('.tmp\' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $d -Force | Out-Null
    return $d
}

function Complete-Tests {
    Write-Host "`n$script:Passes passed, $script:Failures failed"
    $tmp = Join-Path $PSScriptRoot '.tmp'
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    if ($script:Failures -gt 0) { exit 1 } else { exit 0 }
}

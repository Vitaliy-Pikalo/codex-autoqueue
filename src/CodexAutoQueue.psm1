# CodexAutoQueue.psm1 - core helpers for codex-autoqueue
# Compatible with Windows PowerShell 5.1 and PowerShell 7+. ASCII only on purpose.

Set-StrictMode -Version 2.0

$script:AllowedModes    = @('new', 'resume-last', 'resume')
$script:AllowedSandbox  = @('read-only', 'workspace-write', 'danger-full-access')

function Get-AutoQueueHome {
    <# Root folder for queue state. Override with $env:CODEX_AUTOQUEUE_HOME. #>
    if ($env:CODEX_AUTOQUEUE_HOME) { $root = $env:CODEX_AUTOQUEUE_HOME }
    else { $root = Join-Path $HOME '.codex-autoqueue' }
    foreach ($sub in 'pending', 'done', 'failed', 'logs') {
        $p = Join-Path $root $sub
        if (-not (Test-Path -LiteralPath $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null }
    }
    return $root
}

Export-ModuleMember -Function Get-AutoQueueHome

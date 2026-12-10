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

function Read-CodexTask {
    <#
    Parse a .task file. Format:
        mode: new            (new | resume-last | resume)
        cwd: C:\path\to\repo
        sandbox: workspace-write
        session: <uuid>      (required for mode: resume)
        model: <model>       (optional)
        max_attempts: 3      (optional)
        ---
        prompt text, any number of lines
    Header is optional; a file with no '---' line is all prompt (mode new).
    #>
    param([Parameter(Mandatory)][string]$Path)

    $lines = @(Get-Content -LiteralPath $Path -Encoding UTF8)
    $task = [ordered]@{
        path = $Path; mode = 'new'; cwd = $null; sandbox = 'workspace-write'
        session = $null; model = $null; max_attempts = 3; attempts = 0; prompt = ''
    }
    $sep = [array]::IndexOf($lines, '---')
    $body = $lines
    if ($sep -ge 0) {
        $header = if ($sep -gt 0) { $lines[0..($sep - 1)] } else { @() }  # guard: 0..-1 would wrap around
        foreach ($line in $header) {
            if ($line -match '^\s*#' -or $line.Trim() -eq '') { continue }
            if ($line -notmatch '^\s*([A-Za-z_]+)\s*:\s*(.*?)\s*$') { throw "Bad header line in ${Path}: '$line'" }
            $key = $Matches[1].ToLower(); $val = $Matches[2]
            if (-not $task.Contains($key) -or $key -in 'path', 'prompt') { throw "Unknown header key '$key' in $Path" }
            if ($key -in 'max_attempts', 'attempts') { $val = [int]$val }
            $task[$key] = $val
        }
        $body = if ($sep + 1 -le $lines.Count - 1) { $lines[($sep + 1)..($lines.Count - 1)] } else { @() }
    }
    $task.prompt = (($body | ForEach-Object { $_ }) -join "`n").Trim()

    if ($task.mode -notin $script:AllowedModes) { throw "mode must be one of $($script:AllowedModes -join ', ') in $Path" }
    if ($task.sandbox -notin $script:AllowedSandbox) { throw "sandbox must be one of $($script:AllowedSandbox -join ', ') in $Path" }
    if ($task.mode -eq 'resume' -and -not $task.session) { throw "mode: resume needs a session: line in $Path" }
    if ($task.mode -eq 'new' -and -not $task.prompt) { throw "mode: new needs a prompt in $Path" }
    if ($task.mode -ne 'new' -and -not $task.prompt) { $task.prompt = 'continue where you left off' }
    if ($task.cwd -and -not (Test-Path -LiteralPath $task.cwd -PathType Container)) { throw "cwd does not exist: $($task.cwd)" }
    return [pscustomobject]$task
}

Export-ModuleMember -Function Get-AutoQueueHome, Read-CodexTask

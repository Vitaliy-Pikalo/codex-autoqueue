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
        approvals: manual    (manual | auto; auto passes --approve-for-me)
        max_attempts: 3      (optional)
        ---
        prompt text, any number of lines
    Header is optional; a file with no '---' line is all prompt (mode new).
    #>
    param([Parameter(Mandatory)][string]$Path)

    $lines = @(Get-Content -LiteralPath $Path -Encoding UTF8)
    $task = [ordered]@{
        path = $Path; mode = 'new'; cwd = $null; sandbox = 'workspace-write'
        session = $null; model = $null; approvals = 'manual'; max_attempts = 3; attempts = 0; prompt = ''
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
    if ($task.approvals -notin 'manual', 'auto') { throw "approvals must be manual or auto in $Path" }
    if ($task.mode -eq 'resume' -and -not $task.session) { throw "mode: resume needs a session: line in $Path" }
    if ($task.mode -eq 'new' -and -not $task.prompt) { throw "mode: new needs a prompt in $Path" }
    if ($task.mode -ne 'new' -and -not $task.prompt) { $task.prompt = 'continue where you left off' }
    if ($task.cwd -and -not (Test-Path -LiteralPath $task.cwd -PathType Container)) { throw "cwd does not exist: $($task.cwd)" }
    return [pscustomobject]$task
}

function Get-CodexExecArgs {
    <#
    Build the argument list for `codex exec`. The prompt is NOT included: it is sent on stdin
    via the '-' placeholder, so multi-line prompts and quotes survive Windows argument parsing.
    Global options must come before the `resume` subcommand.
    #>
    param([Parameter(Mandatory)]$Task)
    $a = New-Object System.Collections.Generic.List[string]
    $a.Add('exec'); $a.Add('--json'); $a.Add('--skip-git-repo-check')
    $a.Add('--sandbox'); $a.Add($Task.sandbox)
    if ($Task.cwd)   { $a.Add('--cd'); $a.Add($Task.cwd) }
    if ($Task.model) { $a.Add('--model'); $a.Add($Task.model) }
    # codex exec can't ask you to approve anything, it rejects the request. 'auto' routes those
    # requests through codex's automatic reviewer (--approve-for-me) instead.
    if ($Task.PSObject.Properties['approvals'] -and $Task.approvals -eq 'auto') { $a.Add('--approve-for-me') }
    switch ($Task.mode) {
        'resume-last' { $a.Add('resume'); $a.Add('--last') }
        'resume'      { $a.Add('resume'); $a.Add($Task.session) }
    }
    $a.Add('-')
    return ,$a.ToArray()
}

$script:LimitPattern = '(?i)usage[ _-]?limit|hit your limit|reached your limit|rate[ _-]?limit|too many requests|wait for limits to reset|try again (after|at|in)'

function Get-CodexRunOutcome {
    <#
    Classify a finished `codex exec` run.
      completed : exit 0
      limited   : non-zero exit and the output mentions a usage / rate limit
      failed    : anything else
    To avoid misreading a task whose *content* mentions rate limits (e.g. "add rate limiting
    to the API"), only non-zero runs are checked, and only on plain stderr lines and JSONL
    events of type error / turn.failed - never on agent messages or command output.
    Also returns the thread id from the JSONL stream (thread.started), so a task cut off
    mid-run can be resumed instead of restarted from scratch.
    #>
    param([int]$ExitCode, [string]$Output)
    $thread = $null
    if ($Output -match '"thread_id"\s*:\s*"([^"]+)"') { $thread = $Matches[1] }
    $errorText = (($Output -split "`r?`n") | Where-Object {
        ($_ -notmatch '^\s*\{') -or ($_ -match '"type"\s*:\s*"(error|turn\.failed)"')
    }) -join "`n"
    if ($ExitCode -eq 0) { $state = 'completed' }
    elseif ($errorText -match $script:LimitPattern) { $state = 'limited' }
    else { $state = 'failed' }
    $hint = $null
    if ($state -eq 'limited' -and $errorText -match '(?i)try again (?:at|after|in) ([^\r\n"]+?)\.?(?:"|\r?\n|$)') { $hint = $Matches[1].Trim() }
    return [pscustomobject]@{ state = $state; thread_id = $thread; reset_hint = $hint }
}

function ConvertTo-ResetTime {
    <#
    Turn codex's "try again at/after/in ..." text into a local DateTime, or $null if unsure.
    Handles "3:57 PM", "Dec 10, 07:30", "Dec 10, 2026 7:30 AM", "45 minutes", "2 hours".
    A bare time earlier than now means tomorrow.
    #>
    param([string]$Hint, [datetime]$Now = (Get-Date))
    if (-not $Hint) { return $null }
    if ($Hint -match '^(\d+)\s*(minute|min|hour|hr|day)s?$') {
        $n = [int]$Matches[1]
        switch -Regex ($Matches[2]) { '^min' { return $Now.AddMinutes($n) } '^h' { return $Now.AddHours($n) } '^day' { return $Now.AddDays($n) } }
    }
    # Exact formats only: loose TryParse reads "Dec 12, 07:30" as a year/hour mix.
    $culture = [Globalization.CultureInfo]::GetCultureInfo('en-US')
    $formats = [string[]]@(
        'h:mm tt', 'h:mmtt', 'H:mm', 'HH:mm',
        'MMM d, H:mm', 'MMM d, HH:mm', 'MMM d, h:mm tt', 'MMM d H:mm', 'MMM d h:mm tt',
        'MMM d, yyyy H:mm', 'MMM d, yyyy h:mm tt', 'MMMM d, H:mm', 'MMMM d, h:mm tt', 'M/d/yyyy h:mm tt', 'M/d/yyyy H:mm'
    )
    $parsed = [datetime]::MinValue
    $clean = ($Hint -replace '\s+', ' ').Trim()
    if (-not [datetime]::TryParseExact($clean, $formats, $culture, [Globalization.DateTimeStyles]::AllowWhiteSpaces, [ref]$parsed)) { return $null }
    $hasDate = $clean -match '(?i)^[a-z]|/'
    if (-not $hasDate) {
        $parsed = $Now.Date.Add($parsed.TimeOfDay)
        if ($parsed -le $Now) { $parsed = $parsed.AddDays(1) }
    } elseif ($Hint -notmatch '\b\d{4}\b') {
        $parsed = New-Object DateTime($Now.Year, $parsed.Month, $parsed.Day, $parsed.Hour, $parsed.Minute, 0)
        if ($parsed -lt $Now.AddDays(-1)) { $parsed = $parsed.AddYears(1) }   # "Jan 2" seen in late December
    }
    return $parsed
}

function Resolve-CodexBin {
    <# Path to the codex launcher. Override with $env:CODEX_AUTOQUEUE_CODEX_BIN (used by tests). #>
    if ($env:CODEX_AUTOQUEUE_CODEX_BIN) { return $env:CODEX_AUTOQUEUE_CODEX_BIN }
    foreach ($name in 'codex.cmd', 'codex.exe', 'codex') {
        $c = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($c) { return $c.Source }
    }
    throw 'codex CLI not found on PATH. Install it with: npm install -g @openai/codex'
}

function Invoke-CodexProcess {
    <#
    Run codex with the given args, send the prompt on stdin (UTF-8, no BOM), capture stdout+stderr.
    .cmd launchers (npm shims) are run through cmd.exe. Returns exit code and combined output.
    #>
    param(
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$Prompt,
        [string]$WorkingDirectory = $PWD.Path,
        [int]$TimeoutMinutes = 240
    )
    $bin = Resolve-CodexBin
    $quoted = ($Arguments | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    if ($bin -match '\.(cmd|bat)$') {
        $psi.FileName = $env:ComSpec
        $psi.Arguments = '/d /s /c ""' + $bin + '" ' + $quoted + '"'
    } else {
        $psi.FileName = $bin
        $psi.Arguments = $quoted
    }
    $psi.WorkingDirectory = $WorkingDirectory
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    $p = [System.Diagnostics.Process]::Start($psi)
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($Prompt)
    $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    $p.StandardInput.Close()

    $timedOut = -not $p.WaitForExit($TimeoutMinutes * 60 * 1000)
    if ($timedOut) {
        # kill the whole tree: cmd.exe -> node -> codex
        & taskkill.exe /T /F /PID $p.Id 2>&1 | Out-Null
        $p.WaitForExit()
    }
    $output = $outTask.Result + "`n" + $errTask.Result
    $code = if ($timedOut) { 124 } else { $p.ExitCode }
    return [pscustomobject]@{ exit_code = $code; output = $output; timed_out = $timedOut }
}

function Write-CodexTask {
    <# Serialize a task object back to its .task file (header + --- + prompt). #>
    param([Parameter(Mandatory)]$Task, [string]$Path = $Task.path)
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($k in 'mode', 'cwd', 'sandbox', 'session', 'model', 'approvals', 'max_attempts', 'attempts') {
        $v = $Task.$k
        if ($null -ne $v -and "$v" -ne '') { $lines.Add("${k}: $v") }
    }
    $lines.Add('---')
    $lines.Add($Task.prompt)
    [System.IO.File]::WriteAllText($Path, ($lines -join "`r`n") + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
}

function Write-AutoQueueLog {
    param([Parameter(Mandatory)][string]$Message)
    $log = Join-Path (Get-AutoQueueHome) 'logs\autoqueue.log'
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $log -Value $line -Encoding UTF8
    Write-Host $line
}

function Move-TaskFile {
    param([string]$Path, [string]$ToFolder)
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $dest = Join-Path $ToFolder ("$stamp-" + (Split-Path $Path -Leaf))
    Move-Item -LiteralPath $Path -Destination $dest -Force
    return $dest
}

function Invoke-AutoQueue {
    <#
    Process pending tasks oldest-first (by file name).
      completed -> moved to done\
      limited   -> left in pending\, loop stops (nothing else will run either).
                   If the run had already started a thread, the task is rewritten to
                   `mode: resume` on that thread so the next try continues instead of restarting.
      failed    -> attempts += 1; moved to failed\ once attempts >= max_attempts
    A full transcript of every run goes to logs\<task>-<time>.jsonl.
    Returns a summary object. -DryRun prints what would run without calling codex.
    #>
    param([int]$TimeoutMinutes = 240, [switch]$DryRun, [switch]$Force)
    $root = Get-AutoQueueHome
    $summary = [ordered]@{ completed = 0; limited = 0; failed = 0; skipped = 0; waiting_until = $null }
    $files = @(Get-ChildItem -LiteralPath (Join-Path $root 'pending') -Filter '*.task' -File | Sort-Object Name)
    if ($files.Count -eq 0) { return [pscustomobject]$summary }

    # If the last limit message told us when it resets, don't poke codex before then.
    # Every attempt opens a new (empty) thread in your Codex history, so polling blindly is noisy.
    $nextTryFile = Join-Path $root 'next-try.txt'
    if ((Test-Path -LiteralPath $nextTryFile) -and -not $Force -and -not $DryRun) {
        $nextTry = [datetime]::MinValue
        $raw = (Get-Content -LiteralPath $nextTryFile -Raw).Trim()
        if ([datetime]::TryParse($raw, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$nextTry) -and (Get-Date) -lt $nextTry) {
            $summary.waiting_until = $nextTry
            return [pscustomobject]$summary
        }
        Remove-Item -LiteralPath $nextTryFile -Force
    }

    foreach ($f in $files) {
        try { $task = Read-CodexTask $f.FullName }
        catch {
            Write-AutoQueueLog "INVALID $($f.Name): $($_.Exception.Message)"
            $dest = Move-TaskFile $f.FullName (Join-Path $root 'failed')
            Set-Content -LiteralPath "$dest.error.txt" -Value $_.Exception.Message -Encoding UTF8
            $summary.failed++; continue
        }
        $codexArgs = Get-CodexExecArgs $task
        if ($DryRun) {
            Write-AutoQueueLog "DRYRUN $($f.Name): codex $($codexArgs -join ' ')  <<< $($task.prompt.Split("`n")[0])"
            $summary.skipped++; continue
        }

        Write-AutoQueueLog "START $($f.Name) mode=$($task.mode) cwd=$($task.cwd)"
        $wd = if ($task.cwd) { $task.cwd } else { $HOME }
        $run = Invoke-CodexProcess -Arguments $codexArgs -Prompt $task.prompt -WorkingDirectory $wd -TimeoutMinutes $TimeoutMinutes
        $logFile = Join-Path $root ('logs\' + $f.BaseName + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.jsonl')
        [System.IO.File]::WriteAllText($logFile, $run.output, (New-Object System.Text.UTF8Encoding($false)))
        $outcome = Get-CodexRunOutcome -ExitCode $run.exit_code -Output $run.output

        switch ($outcome.state) {
            'completed' {
                $dest = Move-TaskFile $f.FullName (Join-Path $root 'done')
                if (Test-Path -LiteralPath $nextTryFile) { Remove-Item -LiteralPath $nextTryFile -Force }  # usage is back
                Write-AutoQueueLog "DONE  $($f.Name) -> $(Split-Path $dest -Leaf)"
                $summary.completed++
            }
            'limited' {
                # Only switch to resume if the agent actually did something; a thread that hit the
                # limit on its first request is empty, and "continue" would mean nothing to it.
                $madeProgress = $run.output -match '"type"\s*:\s*"item\.completed"'
                if ($outcome.thread_id -and $madeProgress -and $task.mode -ne 'resume') {
                    $task.mode = 'resume'; $task.session = $outcome.thread_id
                    $task.prompt = 'You were interrupted by a usage limit. Continue the task from where you stopped.'
                    Write-CodexTask $task
                    Write-AutoQueueLog "LIMIT $($f.Name): cut off mid-run, will resume thread $($outcome.thread_id)"
                } else {
                    Write-AutoQueueLog "LIMIT $($f.Name): usage limit still active"
                }
                $resetAt = ConvertTo-ResetTime $outcome.reset_hint
                if ($resetAt -and $resetAt -gt (Get-Date) -and $resetAt -lt (Get-Date).AddDays(8)) {
                    $resetAt = $resetAt.AddMinutes(1)   # small buffer past the reset
                    Set-Content -LiteralPath $nextTryFile -Value $resetAt.ToString('o') -Encoding ASCII
                    $summary.waiting_until = $resetAt
                    Write-AutoQueueLog "WAIT  codex says try again $($outcome.reset_hint); next attempt after $($resetAt.ToString('yyyy-MM-dd HH:mm'))"
                }
                $summary.limited++
                return [pscustomobject]$summary
            }
            default {
                $task.attempts = [int]$task.attempts + 1
                if ($task.attempts -ge [int]$task.max_attempts) {
                    Write-CodexTask $task
                    $dest = Move-TaskFile $f.FullName (Join-Path $root 'failed')
                    Write-AutoQueueLog "FAIL  $($f.Name): gave up after $($task.attempts) attempts (exit $($run.exit_code)), see $logFile"
                } else {
                    Write-CodexTask $task
                    Write-AutoQueueLog "FAIL  $($f.Name): attempt $($task.attempts)/$($task.max_attempts) (exit $($run.exit_code)), see $logFile"
                }
                $summary.failed++
            }
        }
    }
    return [pscustomobject]$summary
}

Export-ModuleMember -Function Get-AutoQueueHome, Read-CodexTask, Write-CodexTask, Write-AutoQueueLog, Get-CodexExecArgs, Get-CodexRunOutcome, ConvertTo-ResetTime, Resolve-CodexBin, Invoke-CodexProcess, Invoke-AutoQueue

. (Join-Path $PSScriptRoot '_assert.ps1')
Import-Module (Join-Path $PSScriptRoot '..\src\CodexAutoQueue.psm1') -Force

Write-Host 'Read-CodexTask'
$d = New-TestDir

$f = Join-Path $d 'plain.task'
Set-Content $f "add unit tests`nfor the parser" -Encoding UTF8
$t = Read-CodexTask $f
Assert-Equal 'new' $t.mode 'no header -> mode new'
Assert-Equal "add unit tests`nfor the parser" $t.prompt 'no header -> whole file is prompt'
Assert-Equal 'workspace-write' $t.sandbox 'default sandbox'

$f = Join-Path $d 'full.task'
Set-Content $f "# comment`nmode: resume-last`ncwd: $d`nsandbox: read-only`nmax_attempts: 5`n---`n" -Encoding UTF8
$t = Read-CodexTask $f
Assert-Equal 'resume-last' $t.mode 'header mode'
Assert-Equal $d $t.cwd 'header cwd'
Assert-Equal 5 $t.max_attempts 'max_attempts parsed as int'
Assert-Equal 'continue where you left off' $t.prompt 'resume with empty body -> default prompt'

$f = Join-Path $d 'leadsep.task'
Set-Content $f "---`nhello" -Encoding UTF8
Assert-Equal 'hello' (Read-CodexTask $f).prompt 'separator on first line is safe'

$f = Join-Path $d 'bad1.task'; Set-Content $f "mode: yolo`n---`nx" -Encoding UTF8
Assert-Throws { Read-CodexTask $f } 'invalid mode throws'
$f = Join-Path $d 'bad2.task'; Set-Content $f "mode: resume`n---`nx" -Encoding UTF8
Assert-Throws { Read-CodexTask $f } 'resume without session throws'
$f = Join-Path $d 'bad3.task'; Set-Content $f "colour: blue`n---`nx" -Encoding UTF8
Assert-Throws { Read-CodexTask $f } 'unknown key throws'
$f = Join-Path $d 'bad4.task'; Set-Content $f "cwd: C:\definitely\not\here`n---`nx" -Encoding UTF8
Assert-Throws { Read-CodexTask $f } 'missing cwd throws'
$f = Join-Path $d 'bad5.task'; Set-Content $f "mode: new`n---`n" -Encoding UTF8
Assert-Throws { Read-CodexTask $f } 'new task with empty prompt throws'

Complete-Tests

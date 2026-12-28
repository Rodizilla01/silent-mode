# Silent Mode: stop background jobs (Windows Task Scheduler) from popping up console windows.
#   Silent ON   - jobs keep running, but through `conhost --headless`, so no window appears
#   Silent OFF  - put every job back exactly as it was
#   Pause       - stop new runs from starting (runs already going finish normally)
#   Continue    - turn them back on, and start once any job that missed a run while paused
# No arguments opens the window with buttons. For scripts: -Mode on|off|pause|continue|status
param([ValidateSet('gui', 'on', 'off', 'pause', 'continue', 'status')][string]$Mode = 'gui',
      [string]$Match = '')  # optional regex on a job's command line, to narrow which jobs it touches

$ErrorActionPreference = 'Stop'
$stateFile = Join-Path $PSScriptRoot 'silent-mode-state.json'

function Load-State {
    if (Test-Path $stateFile) { $s = Get-Content $stateFile -Raw | ConvertFrom-Json }
    else { $s = [pscustomobject]@{} }
    foreach ($k in 'original', 'paused') { if (-not $s.$k) { $s | Add-Member -Force NoteProperty $k @() } }
    $s
}
function Save-State($s) { [IO.File]::WriteAllText($stateFile, ($s | ConvertTo-Json -Depth 5)) }

# Your own jobs: top-level tasks that run as you (only those can pop windows on your desktop).
# Microsoft's and apps' tasks in subfolders, and SYSTEM/service tasks, are never touched.
function Get-Jobs {
    $me = "$env:USERDOMAIN\$env:USERNAME"
    Get-ScheduledTask -TaskPath '\' | Where-Object {
        ($_.Principal.UserId -eq $env:USERNAME -or $_.Principal.UserId -eq $me) -and
        ($_.Actions | Where-Object { Test-Console $_ }) -and
        ("$($_.Actions.Execute) $($_.Actions.Arguments)") -match $Match }
}
# Console programs are what pop a window; GUI apps (OneDrive, Zoom...) are left alone.
# conhost/wscript count too, so jobs that Silent Mode already hid stay listed for Silent OFF.
function Test-Console($a) {
    (Split-Path $a.Execute.Trim('"') -Leaf) -match '(?i)^(.+\.(cmd|bat)|cmd|powershell|pwsh|python|py|node|bash|conhost|wscript)(\.exe)?$'
}
function Test-Hidden($a) { $a.Execute -match '(?i)wscript|conhost' }

function Set-Silent {
    $s = Load-State; $n = 0
    foreach ($t in Get-Jobs) {
        if ($t.Actions.Count -ne 1) { continue }   # shortcut: only single-action jobs, all of today's are
        $a = $t.Actions[0]
        if (Test-Hidden $a) { continue }
        # conhost starts .cmd files itself; wrapping them in cmd.exe /c broke the quoting (tested)
        $p = @{ Execute = 'conhost.exe'; Argument = "--headless `"$($a.Execute.Trim('"'))`" $($a.Arguments)".TrimEnd() }
        if ($a.WorkingDirectory) { $p.WorkingDirectory = $a.WorkingDirectory }   # some jobs have none
        $new = New-ScheduledTaskAction @p
        $s.original = @($s.original | Where-Object { $_.name -ne $t.TaskName }) + [pscustomobject]@{
            name = $t.TaskName; path = $t.TaskPath; execute = $a.Execute; arguments = $a.Arguments; dir = $a.WorkingDirectory }
        Save-State $s   # saved before each change, so a failure never loses an original
        Set-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Action $new | Out-Null
        $n++
    }
    "Silent ON: $n job(s) now run hidden."
}

function Set-Loud {
    $s = Load-State; $n = 0; $left = @()
    foreach ($o in $s.original) {
        try {
            $p = @{ Execute = $o.execute }
            if ($o.arguments) { $p.Argument = $o.arguments }
            if ($o.dir) { $p.WorkingDirectory = $o.dir }
            $act = New-ScheduledTaskAction @p
            Set-ScheduledTask -TaskName $o.name -TaskPath $o.path -Action $act | Out-Null; $n++
        } catch { $left += $o; Write-Warning "Could not restore $($o.name): $($_.Exception.Message)" }
    }
    $s.original = @($left); Save-State $s
    "Silent OFF: $n job(s) restored to how they were."
}

function Set-Paused {
    $s = Load-State; $n = 0
    foreach ($t in Get-Jobs | Where-Object State -ne 'Disabled') {
        $next = (Get-ScheduledTaskInfo -TaskName $t.TaskName -TaskPath $t.TaskPath).NextRunTime
        $s.paused = @($s.paused | Where-Object { $_.name -ne $t.TaskName }) + [pscustomobject]@{
            name = $t.TaskName; path = $t.TaskPath; next = if ($next) { $next.ToString('o') } else { $null } }
        Save-State $s
        Disable-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath | Out-Null; $n++
    }
    "Paused $n job(s). Anything already running finishes on its own."
}

function Set-Continue {
    $s = Load-State; $n = 0; $caught = @()
    foreach ($p in $s.paused) {
        Enable-ScheduledTask -TaskName $p.name -TaskPath $p.path | Out-Null; $n++
        # A disabled job skips its runs entirely, so start once any that came due while paused
        if ($p.next -and [datetime]$p.next -lt (Get-Date)) {
            Start-ScheduledTask -TaskName $p.name -TaskPath $p.path; $caught += $p.name
        }
    }
    $s.paused = @(); Save-State $s
    "Continued $n job(s)." + $(if ($caught) { " Caught up $($caught.Count) missed run(s): $($caught -join ', ')." } else { '' })
}

function Get-Status {
    $s = Load-State
    $jobs = @(Get-Jobs)
    $loud = @($jobs | Where-Object { $_.State -ne 'Disabled' -and $_.Actions.Count -eq 1 -and -not (Test-Hidden $_.Actions[0]) })
    "Silent mode: " + $(if ($s.original.Count) { "ON ($($s.original.Count) jobs hidden)" } else { 'OFF' })
    "Jobs:        " + $(if ($s.paused.Count) { "PAUSED ($($s.paused.Count) jobs)" } else { 'running' })
    "Can still pop up: $($loud.Count)" + $(if ($loud) { " - " + (($loud | ForEach-Object TaskName) -join ', ') })
}

switch ($Mode) {
    'on' { Set-Silent; return } 'off' { Set-Loud; return }
    'pause' { Set-Paused; return } 'continue' { Set-Continue; return }
    'status' { Get-Status; return }
}

# ---- Window ----
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$f = New-Object Windows.Forms.Form -Property @{ Text = 'Silent Mode'; Size = '460,360'; StartPosition = 'CenterScreen'
    FormBorderStyle = 'FixedDialog'; MaximizeBox = $false; Font = New-Object Drawing.Font('Segoe UI', 10) }
$box = New-Object Windows.Forms.TextBox -Property @{ Multiline = $true; ReadOnly = $true; ScrollBars = 'Vertical'
    Location = '12,12'; Size = '420,170'; TabStop = $false }
$f.Controls.Add($box)
function Show-Result([scriptblock]$do) {
    $f.UseWaitCursor = $true; $f.Refresh()
    try { $msg = (& $do) -join "`r`n" } catch { $msg = "Error: $($_.Exception.Message)" }
    $box.Text = $msg + "`r`n`r`n" + ((Get-Status) -join "`r`n")
    $f.UseWaitCursor = $false
}
$buttons = @(
    @('Silent ON', '12,195', { Set-Silent }), @('Silent OFF', '228,195', { Set-Loud }),
    @('Pause jobs', '12,250', { Set-Paused }), @('Continue jobs', '228,250', { Set-Continue }))
foreach ($b in $buttons) {
    $btn = New-Object Windows.Forms.Button -Property @{ Text = $b[0]; Location = $b[1]; Size = '204,45' }
    $act = $b[2]; $btn.Add_Click({ Show-Result $act }.GetNewClosure()); $f.Controls.Add($btn)
}
$f.Add_Shown({ Show-Result { 'Ready.' } })
[void]$f.ShowDialog()

#requires -Version 5.1

Add-Type -AssemblyName System.Drawing, System.Windows.Forms

# -- config ------------------------------------
$Global:CodexPort    = 4000
$Global:ClaudePort   = 4001
$Global:CodexLog     = Join-Path $PSScriptRoot "codex-bridge.log"
$Global:ClaudeLog    = Join-Path $PSScriptRoot "claude-proxy.log"
$Global:CodexPidFile = Join-Path $PSScriptRoot ".codex.pid"
$Global:ClaudePidFile= Join-Path $PSScriptRoot ".claude.pid"
$Global:CodexProc    = $null
$Global:ClaudeProc   = $null

# read API key from env (never hardcode!)
$Global:DeepSeekKey = $env:DEEPSEEK_API_KEY
if (-not $Global:DeepSeekKey) {
    $msg = "DEEPSEEK_API_KEY not set. Create .env file and set it, or set the environment variable."
    [System.Windows.Forms.MessageBox]::Show($msg, "Config Error", "OK", "Error") | Out-Null
    exit 1
}

function Get-ProcessByPort($port) {
    $conn = netstat -ano 2>$null | Select-String ":$port\s" | Select-String "LISTENING"
    if ($conn) {
        foreach ($c in $conn) {
            $foundPid = ($c.Line.Trim() -split '\s+')[-1]
            $p = Get-Process -Id $foundPid -ErrorAction SilentlyContinue
            if ($p) { return $p }
        }
    }
    return $null
}

function Write-Log($file, $msg) {
    $line = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $msg"
    Add-Content -Path $file -Value $line -ErrorAction SilentlyContinue
}

# -- Codex bridge -------------------------------
function Start-CodexBridge {
    $existing = Get-ProcessByPort $Global:CodexPort
    if ($existing) { $Global:CodexProc = $existing; return $true }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "deepseek2responses"
        $psi.Arguments = "--port $($Global:CodexPort) --no-auth"
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $psi.EnvironmentVariables["DEEPSEEK_API_KEY"] = $Global:DeepSeekKey

        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $psi
        if (-not $proc.Start()) { return $false }
        $proc.Id | Out-File -FilePath $Global:CodexPidFile -Force
        $Global:CodexProc = $proc
        Start-Sleep -Milliseconds 500
        if ($proc.HasExited) { return $false }

        $lf = $Global:CodexLog
        Start-Job -ScriptBlock { param($p,$l); while (-not $p.HasExited) { $ln=$p.StandardOutput.ReadLine(); if ($ln) { Add-Content -Path $l -Value "[$(Get-Date -Format HH:mm:ss)] $ln" } } } -ArgumentList $proc, $lf | Out-Null
        return $true
    } catch { return $false }
}

function Stop-CodexBridge {
    $log = $Global:CodexLog
    try {
        $conn = netstat -ano 2>$null | Select-String ":$($Global:CodexPort)\s" | Select-String "LISTENING"
        if ($conn) {
            foreach ($c in $conn) {
                $foundPid = ($c.Line.Trim() -split '\s+')[-1]
                & "taskkill.exe" "/F" "/PID" $foundPid 2>&1 | Out-Null
                Write-Log $log "Killed PID $foundPid (port $($Global:CodexPort))"
            }
        } else { Write-Log $log "No process on port $($Global:CodexPort)" }
    } catch { Write-Log $log "taskkill error: $_" }
    if ($Global:CodexProc -and -not $Global:CodexProc.HasExited) {
        try { $Global:CodexProc.Kill($true); Write-Log $log "Killed via process object" } catch { Write-Log $log "Kill failed: $_" }
    }
    if (Test-Path $Global:CodexPidFile) { Remove-Item $Global:CodexPidFile -Force -ErrorAction SilentlyContinue }
    $Global:CodexProc = $null
    Start-Sleep -Milliseconds 500
}

# -- Claude proxy -------------------------------
function Start-ClaudeProxy {
    $existing = Get-ProcessByPort $Global:ClaudePort
    if ($existing) { $Global:ClaudeProc = $existing; return $true }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "python"
        $psi.Arguments = "$($PSScriptRoot)\proxy.py"
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true

        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $psi
        if (-not $proc.Start()) { return $false }
        $proc.Id | Out-File -FilePath $Global:ClaudePidFile -Force
        $Global:ClaudeProc = $proc
        Start-Sleep -Milliseconds 800
        if ($proc.HasExited) { return $false }

        $lf = $Global:ClaudeLog
        Start-Job -ScriptBlock { param($p,$l); while (-not $p.HasExited) { $ln=$p.StandardOutput.ReadLine(); if ($ln) { Add-Content -Path $l -Value "[$(Get-Date -Format HH:mm:ss)] $ln" } } } -ArgumentList $proc, $lf | Out-Null
        return $true
    } catch { return $false }
}

function Stop-ClaudeProxy {
    $log = $Global:ClaudeLog
    try {
        $conn = netstat -ano 2>$null | Select-String ":$($Global:ClaudePort)\s" | Select-String "LISTENING"
        if ($conn) {
            foreach ($c in $conn) {
                $foundPid = ($c.Line.Trim() -split '\s+')[-1]
                & "taskkill.exe" "/F" "/PID" $foundPid 2>&1 | Out-Null
                Write-Log $log "Killed PID $foundPid (port $($Global:ClaudePort))"
            }
        } else { Write-Log $log "No process on port $($Global:ClaudePort)" }
    } catch { Write-Log $log "taskkill error: $_" }
    if ($Global:ClaudeProc -and -not $Global:ClaudeProc.HasExited) {
        try { $Global:ClaudeProc.Kill($true); Write-Log $log "Killed via process object" } catch { Write-Log $log "Kill failed: $_" }
    }
    if (Test-Path $Global:ClaudePidFile) { Remove-Item $Global:ClaudePidFile -Force -ErrorAction SilentlyContinue }
    $Global:ClaudeProc = $null
    Start-Sleep -Milliseconds 500
}

# -- tray icon ---------------------------------
$trayIcon = New-Object System.Windows.Forms.NotifyIcon
$trayIcon.Text = "AI Bridge Manager"
$trayIcon.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon((Get-Command powershell.exe).Source)
$trayIcon.Visible = $true

$menu = New-Object System.Windows.Forms.ContextMenuStrip

$statusCodex = New-Object System.Windows.Forms.ToolStripMenuItem
$statusCodex.Enabled = $false
$menu.Items.Add($statusCodex) | Out-Null

$statusClaude = New-Object System.Windows.Forms.ToolStripMenuItem
$statusClaude.Enabled = $false
$menu.Items.Add($statusClaude) | Out-Null

$menu.Items.Add("-") | Out-Null

$toggleCodex = New-Object System.Windows.Forms.ToolStripMenuItem
$menu.Items.Add($toggleCodex) | Out-Null

$toggleClaude = New-Object System.Windows.Forms.ToolStripMenuItem
$menu.Items.Add($toggleClaude) | Out-Null

$menu.Items.Add("-") | Out-Null

$openLogItem = New-Object System.Windows.Forms.ToolStripMenuItem("Open Log Folder")
$openLogItem.add_Click({
    [System.Diagnostics.Process]::Start("explorer.exe", $PSScriptRoot) | Out-Null
})
$menu.Items.Add($openLogItem) | Out-Null

$menu.Items.Add("-") | Out-Null

$quitItem = New-Object System.Windows.Forms.ToolStripMenuItem("Quit")
$quitItem.add_Click({
    Stop-CodexBridge
    Stop-ClaudeProxy
    $trayIcon.Visible = $false
    $trayIcon.Dispose()
    [System.Windows.Forms.Application]::Exit()
})
$menu.Items.Add($quitItem) | Out-Null

$trayIcon.ContextMenuStrip = $menu

$toggleCodex.add_Click({
    $p = Get-ProcessByPort $Global:CodexPort
    if ($p) {
        Stop-CodexBridge
        $trayIcon.ShowBalloonTip(2000, "Codex", "Stopped", [System.Windows.Forms.ToolTipIcon]::Info)
    } else {
        $ok = Start-CodexBridge
        if ($ok) { $trayIcon.ShowBalloonTip(2000, "Codex", "Started on port $($Global:CodexPort)", [System.Windows.Forms.ToolTipIcon]::Info) }
        else { $trayIcon.ShowBalloonTip(3000, "Error", "Codex failed to start", [System.Windows.Forms.ToolTipIcon]::Error) }
    }
    Update-Menu
})

$toggleClaude.add_Click({
    $p = Get-ProcessByPort $Global:ClaudePort
    if ($p) {
        Stop-ClaudeProxy
        $trayIcon.ShowBalloonTip(2000, "Claude", "Stopped", [System.Windows.Forms.ToolTipIcon]::Info)
    } else {
        $ok = Start-ClaudeProxy
        if ($ok) { $trayIcon.ShowBalloonTip(2000, "Claude", "Started on port $($Global:ClaudePort)", [System.Windows.Forms.ToolTipIcon]::Info) }
        else { $trayIcon.ShowBalloonTip(3000, "Error", "Claude failed to start", [System.Windows.Forms.ToolTipIcon]::Error) }
    }
    Update-Menu
})

function Update-Menu {
    $cx = Get-ProcessByPort $Global:CodexPort
    $cl = Get-ProcessByPort $Global:ClaudePort

    if ($cx) {
        $Global:CodexProc = $cx
        $statusCodex.Text = "Codex: Running (port $($Global:CodexPort))"
        $statusCodex.ForeColor = [System.Drawing.Color]::ForestGreen
        $toggleCodex.Text = "Stop Codex"
        $toggleCodex.ForeColor = [System.Drawing.Color]::DarkRed
    } else {
        $statusCodex.Text = "Codex: Stopped"
        $statusCodex.ForeColor = [System.Drawing.Color]::Gray
        $toggleCodex.Text = "Start Codex"
        $toggleCodex.ForeColor = [System.Drawing.Color]::ForestGreen
    }

    if ($cl) {
        $Global:ClaudeProc = $cl
        $statusClaude.Text = "Claude: Running (port $($Global:ClaudePort))"
        $statusClaude.ForeColor = [System.Drawing.Color]::ForestGreen
        $toggleClaude.Text = "Stop Claude"
        $toggleClaude.ForeColor = [System.Drawing.Color]::DarkRed
    } else {
        $statusClaude.Text = "Claude: Stopped"
        $statusClaude.ForeColor = [System.Drawing.Color]::Gray
        $toggleClaude.Text = "Start Claude"
        $toggleClaude.ForeColor = [System.Drawing.Color]::ForestGreen
    }
}

Update-Menu
[System.Windows.Forms.Application]::Run()

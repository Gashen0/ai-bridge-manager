<#
.SYNOPSIS
    AI Bridge Manager - CLI version
.DESCRIPTION
    Manage Codex bridge (port 4000) and Claude proxy (port 4001).
.PARAMETER Action
    start, stop, status
.PARAMETER Service
    codex, claude, all
#>

param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet("start", "stop", "status")]
    [string]$Action,
    [Parameter(Position = 1)]
    [ValidateSet("codex", "claude", "all")]
    [string]$Service = "all"
)

$ScriptRoot = Split-Path $PSCommandPath -Parent
$PidFileCodex  = Join-Path $ScriptRoot ".codex.pid"
$PidFileClaude = Join-Path $ScriptRoot ".claude.pid"
$LogCodex      = Join-Path $ScriptRoot "codex-bridge.log"
$LogClaude     = Join-Path $ScriptRoot "claude-proxy.log"

$DeepSeekKey = $env:DEEPSEEK_API_KEY
if (-not $DeepSeekKey) { Write-Host "Error: DEEPSEEK_API_KEY not set" -ForegroundColor Red; exit 1 }

function Get-ProcessByPort($port) {
    $conn = netstat -ano 2>$null | Select-String ":$port\s" | Select-String "LISTENING"
    if ($conn) { foreach ($c in $conn) { $foundPid = ($c.Line.Trim() -split '\s+')[-1]; $p = Get-Process -Id $foundPid -ErrorAction SilentlyContinue; if ($p) { return $p } } }
    return $null
}

function Write-Log($file, $msg) { Add-Content -Path $file -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $msg" -ErrorAction SilentlyContinue }

function Start-Codex {
    $p = Get-ProcessByPort 4000; if ($p) { Write-Host "Codex already running (PID: $($p.Id))" -ForegroundColor Yellow; return }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "deepseek2responses"; $psi.Arguments = "--port 4000 --no-auth"
        $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
        $psi.EnvironmentVariables["DEEPSEEK_API_KEY"] = $DeepSeekKey
        $proc = New-Object System.Diagnostics.Process; $proc.StartInfo = $psi
        if (-not $proc.Start()) { throw "Failed" }
        $proc.Id | Out-File -FilePath $PidFileCodex -Force; Start-Sleep -Milliseconds 500
        if ($proc.HasExited) { throw "Exited immediately" }
        Write-Host "Codex started (PID: $($proc.Id), port 4000)" -ForegroundColor Green; Write-Log $LogCodex "Started"
    } catch { Write-Host "Codex start failed: $_" -ForegroundColor Red }
}

function Stop-Codex {
    $p = Get-ProcessByPort 4000
    if (-not $p) { Write-Host "Codex not running" -ForegroundColor Yellow; return }
    try { & "taskkill.exe" "/F" "/PID" $($p.Id) 2>&1 | Out-Null; Write-Host "Codex stopped" -ForegroundColor Green; Write-Log $LogCodex "Stopped" } catch {}
    if (Test-Path $PidFileCodex) { Remove-Item $PidFileCodex -Force -ErrorAction SilentlyContinue }
}

function Start-Claude {
    $p = Get-ProcessByPort 4001; if ($p) { Write-Host "Claude already running (PID: $($p.Id))" -ForegroundColor Yellow; return }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "python"; $psi.Arguments = "$ScriptRoot\proxy.py"
        $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
        $proc = New-Object System.Diagnostics.Process; $proc.StartInfo = $psi
        if (-not $proc.Start()) { throw "Failed" }
        $proc.Id | Out-File -FilePath $PidFileClaude -Force; Start-Sleep -Milliseconds 800
        if ($proc.HasExited) { throw "Exited immediately" }
        Write-Host "Claude started (PID: $($proc.Id), port 4001)" -ForegroundColor Green; Write-Log $LogClaude "Started"
    } catch { Write-Host "Claude start failed: $_" -ForegroundColor Red }
}

function Stop-Claude {
    $p = Get-ProcessByPort 4001
    if (-not $p) { Write-Host "Claude not running" -ForegroundColor Yellow; return }
    try { & "taskkill.exe" "/F" "/PID" $($p.Id) 2>&1 | Out-Null; Write-Host "Claude stopped" -ForegroundColor Green; Write-Log $LogClaude "Stopped" } catch {}
    if (Test-Path $PidFileClaude) { Remove-Item $PidFileClaude -Force -ErrorAction SilentlyContinue }
}

function Show-Status {
    $cx = Get-ProcessByPort 4000; $cl = Get-ProcessByPort 4001
    Write-Host "`n=== AI Bridge Status ===" -ForegroundColor Cyan
    if ($cx) { Write-Host "  Codex:  Running (PID: $($cx.Id), port 4000)" -ForegroundColor Green } else { Write-Host "  Codex:  Stopped" -ForegroundColor Red }
    if ($cl) { Write-Host "  Claude: Running (PID: $($cl.Id), port 4001)" -ForegroundColor Green } else { Write-Host "  Claude: Stopped" -ForegroundColor Red }
    Write-Host ""
}

switch ($Action) {
    "start"  { if ($Service -in "codex","all") { Start-Codex }; if ($Service -in "claude","all") { Start-Claude } }
    "stop"   { if ($Service -in "codex","all") { Stop-Codex }; if ($Service -in "claude","all") { Stop-Claude } }
    "status" { Show-Status }
}

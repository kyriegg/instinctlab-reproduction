# Pull training outputs from the AutoDL server to this PC. Safe to run repeatedly (only new/changed files are copied).
#   - checkpoints (model_*.pt) are only copied once they have been untouched for 3 minutes (no half-written files)
#   - when model_<FinalIter>.pt exists, everything is copied and TRAINING_DONE_shutdown_the_instance.txt is written
#
#   powershell -ExecutionPolicy Bypass -File sync_from_server.ps1
param(
    [string]$RemoteHost = "<your-autodl-host>",
    [int]$Port = 0,  # set your AutoDL ssh port
    [string]$Key = "$env:USERPROFILE\.ssh\autodl_instinct",
    [string]$Run = "20260920_011638",
    [string]$TrainLog = "train_0920_011629.log",
    [int]$FinalIter = 30000,
    [string]$LocalRoot = "D:\robot paper\instinct_repro\logs_server"
)

$ErrorActionPreference = "Continue"
$sshOpts = @("-i", $Key, "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", "-o", "ConnectTimeout=20", "-o", "ServerAliveInterval=20")
$remoteBase = "/root/autodl-tmp/logs"
$localRun = Join-Path $LocalRoot $Run
$logFile = Join-Path $LocalRoot "sync.log"
$doneFile = Join-Path $LocalRoot "TRAINING_DONE_shutdown_the_instance.txt"

New-Item -ItemType Directory -Force -Path $localRun | Out-Null
function Log($m) {
    $line = "{0} {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $m
    Add-Content -Path $logFile -Value $line
    Write-Host $line
}

if (Test-Path $doneFile) { Log "already finished (marker exists), nothing to do"; exit 0 }

# One ssh call: file list, whether the final checkpoint exists, whether the tmux session is still alive.
$remoteCmd = "cd $remoteBase/$Run && find . -type f \( -name 'model_*.pt' -mmin +3 -o ! -name 'model_*.pt' \) -printf '%s\t%P\n'; echo ==FINAL==; ls model_$FinalIter.pt 2>/dev/null; echo ==TMUX==; (tmux has-session -t instinct_train 2>/dev/null && echo RUNNING || echo NOT_RUNNING)"
$out = & ssh @sshOpts -p $Port "root@$RemoteHost" $remoteCmd
if ($LASTEXITCODE -ne 0) { Log "ssh failed (exit $LASTEXITCODE): instance stopped, or network is down"; exit 1 }

$section = "files"; $files = @(); $finalExists = $false; $running = $false
foreach ($line in $out) {
    if ($line -eq "==FINAL==") { $section = "final"; continue }
    if ($line -eq "==TMUX==")  { $section = "tmux";  continue }
    switch ($section) {
        "files" { if ($line.Trim()) { $files += $line } }
        "final" { if ($line -match "model_$FinalIter\.pt") { $finalExists = $true } }
        "tmux"  { if ($line -match "^RUNNING") { $running = $true } }
    }
}

$copied = 0; $failed = 0
foreach ($line in $files) {
    $parts = $line -split "`t", 2
    if ($parts.Count -lt 2) { continue }
    $size = [int64]$parts[0]; $rel = $parts[1]
    $local = Join-Path $localRun ($rel -replace '/', '\')
    if ((Test-Path $local) -and ((Get-Item $local).Length -eq $size)) { continue }
    New-Item -ItemType Directory -Force -Path (Split-Path $local) | Out-Null
    & scp @sshOpts -P $Port "root@${RemoteHost}:$remoteBase/$Run/$rel" $local 2>$null
    if ($LASTEXITCODE -eq 0) { $copied++; Log "copied $rel ($size bytes)" } else { $failed++; Log "FAILED $rel" }
}

# the console log is appended to continuously: just re-copy it
& scp @sshOpts -P $Port "root@${RemoteHost}:$remoteBase/$TrainLog" (Join-Path $LocalRoot $TrainLog) 2>$null

Log "sync done: $copied copied, $failed failed, $($files.Count) files on server, training running=$running"

if ($finalExists -and $failed -eq 0) {
    $msg = "Training finished and all files were downloaded to $localRun at $(Get-Date). The AutoDL instance is still billing: shut it down in the console."
    Set-Content -Path $doneFile -Value $msg
    Log "TRAINING FINISHED. $msg"
}

param([string]$Work,[string]$Platform)
$ErrorActionPreference = 'Stop'
function Invoke-Worker([string]$Database,[string]$Stage) {
    $opts = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSScriptRoot + '/worker.ps1" -Database "' + $Database + '" -Stage ' + $Stage
    $waitForStage = $Stage -ne 'Crash'
    $child = Start-Process -Wait:$waitForStage "$PSHOME/powershell.exe" -ArgumentList $opts -WindowStyle Hidden -PassThru -RedirectStandardError "$Work/$Stage.err"
    if ($Stage -eq 'Crash') {
        $limit = [datetime]::UtcNow.AddSeconds(120)
        while (!(Select-String -Path "$Work/db/1Cv8Log/*.lgp" -SimpleMatch CHUNK5000 -Quiet -ErrorAction Ignore) -and !$child.HasExited -and [datetime]::UtcNow -lt $limit) {
            Start-Sleep -Milliseconds 100
        }
        if ($child.HasExited -or !(Select-String -Path "$Work/db/1Cv8Log/*.lgp" -SimpleMatch CHUNK5000 -Quiet -ErrorAction Ignore)) { throw "No checkpoint. See $Work/$Stage.err" }
        $child.Kill()
    }
    $child.WaitForExit()
    if ($Stage -ne 'Crash' -and $child.ExitCode -ne 0) { throw "Exit $($child.ExitCode). See $Work/$Stage.err" }
}
$snapshot = "$PSScriptRoot/../../ops/snapshot.ps1"
Invoke-Worker "$Work/db" Prepare
$copy = & $snapshot -Platform $Platform -Output $Work -Database "$Work/db"
Invoke-Worker "$Work/db" Crash
Invoke-Worker "$Work/db" Retry
'OK crash after 5000 rows, rollback, retry and replay 10001'
$restored = & $snapshot -Platform $Platform -Output $Work -Backup $copy.Backup -Sha256 $copy.Sha256
Invoke-Worker $restored.Database Retry
'OK DT restore, retry and replay 10001'


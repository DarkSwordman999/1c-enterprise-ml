function Invoke-LoadMethod($method, [object[]]$values = @()) {
    $db.GetType().InvokeMember($method,'InvokeMethod',$null,$db,$values)
}
$results = @()
$index = 0
$sizes = if ($Scale) { $Scale } else { 1000,5000,10000 }
foreach ($size in $sizes) {
    $trials = switch ($size) { 50000 { 10 } 500000 { 1 } default { 3 } }
    foreach ($iteration in 1..$trials) {
        $index++
        if ((Invoke-LoadMethod 'ПодготовитьНагрузку' @($size,$index)) -ne $size) { throw 'Fixture size' }
        $timer = [Diagnostics.Stopwatch]::StartNew()
        if ((Invoke-LoadMethod 'ВыполнитьНагрузку') -ne 'OK') { throw 'Run' }
        $ms = $timer.ElapsedMilliseconds
        $timer.Restart()
        if ((Invoke-LoadMethod 'ВыполнитьНагрузку') -ne 'OK') { throw 'Replay' }
        $repeat = $timer.ElapsedMilliseconds
        if ((Invoke-LoadMethod 'СверитьНагрузку' @($size,$index)) -ne 'OK') { throw 'Verification' }
        $results += [pscustomobject]@{clients=$size; trial=$iteration; elapsedMs=$ms; replayMs=$repeat}
        "$size $iteration $ms $repeat"
    }
}
$results | Export-Csv "$work/load.csv" -NoTypeInformation -Encoding UTF8

if ($Scale) { return }
# Two independent COM sessions start against the same pending cutoff.
$index++
if ((Invoke-LoadMethod 'ПодготовитьНагрузку' @(10000,$index)) -ne 10000) { throw 'Race fixture' }
$workers = @()
try {
    foreach ($id in 1,2) {
        $workers += Start-Job -ArgumentList $connection,$work,$id -ScriptBlock {
            param($connection,$work,$id)
            $ErrorActionPreference = 'Stop'
            $connector = New-Object -ComObject V85.COMConnector
            $session = $connector.Connect($connection)
            New-Item "$work/ready-$id" -ItemType File | Out-Null
            $limit = [datetime]::UtcNow.AddSeconds(90)
            while (!(Test-Path "$work/go")) {
                if ([datetime]::UtcNow -gt $limit) { throw 'Barrier timeout' }
                Start-Sleep -Milliseconds 10
            }
            $start = [datetime]::UtcNow
            $answer = $session.GetType().InvokeMember('ВыполнитьНагрузку','InvokeMethod',$null,$session,@())
            [pscustomobject]@{worker=$id;start=$start.Ticks;end=[datetime]::UtcNow.Ticks;result=$answer}
        }
    }
    $limit = [datetime]::UtcNow.AddSeconds(90)
    while (!(Test-Path "$work/ready-1") -or !(Test-Path "$work/ready-2")) {
        if ($workers.State -contains 'Failed') { $workers | Receive-Job; throw 'COM startup' }
        if ([datetime]::UtcNow -gt $limit) { throw 'Session timeout' }
        Start-Sleep -Milliseconds 100
    }
    New-Item "$work/go" -ItemType File | Out-Null
    $null = $workers | Wait-Job -Timeout 120
    $race = @($workers | Receive-Job -ErrorAction Stop)
    if ($race.Count -ne 2 -or @($race | Where-Object result -ne 'OK').Count) { throw 'Worker failure' }
    if ([Math]::Max($race[0].start,$race[1].start) -ge [Math]::Min($race[0].end,$race[1].end)) { throw 'No overlap' }
    if ((Invoke-LoadMethod 'СверитьНагрузку' @(10000,$index)) -ne 'OK') { throw 'Concurrent verification' }
    $race | Select-Object worker,start,end,result | Export-Csv "$work/race.csv" -NoTypeInformation -Encoding UTF8
    'OK overlapping sessions=2 clients=10000 versions=1 tasks=0'
} finally {
    $workers | Remove-Job -Force
}

if ((Invoke-LoadMethod 'ПроверитьСбойОчереди') -ne 'OK') { throw 'Queue recovery' }
'OK queue failures=3 skipped=1 healthy=40 partial=0'

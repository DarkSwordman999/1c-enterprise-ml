param([string]$Database,[ValidateSet('Prepare','Crash','Retry','Seed')][string]$Stage)
$ErrorActionPreference = 'Stop'
$connector = New-Object -ComObject V85.COMConnector
$db = $connector.Connect('File="' + $Database + '";')
function Invoke-Check([string]$Method,[object[]]$Values=@()) {
    $db.GetType().InvokeMember($Method,'InvokeMethod',$null,$db,$Values)
}
switch ($Stage) {
    Seed {
        if ((Invoke-Check 'ПодготовитьНагрузку' @(40,1)) -ne 40) { throw 'Seed' }
        if ((Invoke-Check 'ВыполнитьНагрузку') -ne 'OK') { throw 'Seed run' }
    }
    Prepare { if ((Invoke-Check 'ПодготовитьНагрузку' @(10001,1)) -ne 10001) { throw 'Fixture' } }
    Crash { Invoke-Check 'ОборватьРасчет'; throw 'Crash hook missed' }
    Retry {
        if ((Invoke-Check 'ПроверитьОткат') -ne 'OK') { throw 'Rollback' }
        foreach ($attempt in 1,2) {
            if ((Invoke-Check 'ВыполнитьНагрузку') -ne 'OK') { throw 'Retry' }
            if ((Invoke-Check 'СверитьНагрузку' @(10001,1)) -ne 'OK') { throw 'Readback' }
        }
    }
}

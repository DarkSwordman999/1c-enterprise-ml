param([Parameter(Mandatory)][string]$Platform, [switch]$Load, [switch]$Recovery, [switch]$Upgrade, [ValidateSet(50000,100000,500000)][int]$Scale, [switch]$Pipeline, [switch]$Shadow, [string]$Workbook)
$ErrorActionPreference = 'Stop'

if ($Upgrade -and (!$Load -or $Recovery -or $Scale)) { throw 'Upgrade requires -Load alone' }
if ($Recovery -and (!$Load -or $Scale)) { throw 'Recovery requires -Load without -Scale' }
if ($Scale -and !$Load) { throw "Scale requires Load" }
if ($Load -and ($Workbook -or $Pipeline -or $Shadow -or [Environment]::Is64BitProcess)) { throw 'Load requires standalone 32-bit Windows PowerShell' }
$exe = (Resolve-Path $Platform).Path
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$work = Join-Path $env:TEMP ("access-" + [guid]::NewGuid())
New-Item $work -ItemType Directory | Out-Null
Write-Output "Output: $work"
Copy-Item "$PSScriptRoot/cf" "$work/cf" -Recurse
Copy-Item "$root/src/extension" "$work/extension" -Recurse
$files = 'src/model/LogisticRegression.bsl','src/metrics/RankingMetrics.bsl','src/extension/CommonModules/МЛРасчет/Ext/Module.bsl'
$files | ForEach-Object {Get-Content "$root/$_" -Encoding UTF8} |
    Set-Content "$work/extension/CommonModules/МЛРасчет/Ext/Module.bsl" -Encoding UTF8

. "$root/tests/append-features.ps1"

if (!$Workbook -and !$Shadow -and !$Load) { . "$root/tests/synthetic-policy.ps1" }
function Invoke-TestDesigner([string]$Stage, [string[]]$Arguments) {
    $log = "$work/$Stage.log"
    $quoted = $Arguments | ForEach-Object { if ($_ -like "File=*" -or $_ -notmatch "\s") { $_ } else { '"' + $_ + '"' } }
    $process = Start-Process -FilePath $exe -ArgumentList ($quoted + @("/DisableStartupDialogs","/DisableSplash","/Out",('"' + $log + '"'))) -WindowStyle Hidden -Wait -PassThru
    if ($process.ExitCode -ne 0) { Get-Content $log -Encoding UTF8; throw $Stage }
}
@'
Процедура ПроверитьСозданиеЗадач() Экспорт
	СоздатьЗадачиПоПрогнозам("v1", '20260101');
КонецПроцедуры
'@ |Add-Content "$work/extension/CommonModules/МЛРасчет/Ext/Module.bsl" -Encoding UTF8
New-Item "$work/extension/Ext" -ItemType Directory -Force | Out-Null
Get-Content "$PSScriptRoot/Checks.bsl","$PSScriptRoot/Shadow.bsl","$PSScriptRoot/Monitor.bsl" -Encoding UTF8 | Set-Content "$work/extension/Ext/ExternalConnectionModule.bsl" -Encoding UTF8
if ($Load) { Get-Content "$PSScriptRoot/Load.bsl" -Encoding UTF8 | Add-Content "$work/extension/Ext/ExternalConnectionModule.bsl" -Encoding UTF8 }
if ($Workbook) {
    if ($Pipeline) { throw 'Choose either -Pipeline or -Workbook' }
    $Workbook = (Resolve-Path -LiteralPath $Workbook).Path
    if ((Get-FileHash -LiteralPath $Workbook).Hash -ne 'BCBE73B35F5B7BABF197FB0CB983A11F5D9FF929078D4AA53D171B1F2DF2E980') {
        throw 'Expected the original Online Retail II workbook'
    }
    Get-Content "$root/src/ML_ПрогнозОттока/Ext/ObjectModule.bsl","$PSScriptRoot/ReadWorkbook.bsl" -Encoding UTF8 |
        Add-Content "$work/cf/Ext/ExternalConnectionModule.bsl" -Encoding UTF8
    Get-Content "$PSScriptRoot/Replay.bsl" -Encoding UTF8 |
        Add-Content "$work/extension/CommonModules/МЛРасчет/Ext/Module.bsl" -Encoding UTF8
    'Функция ПроверитьИсторию(Таблицы) Экспорт
        Возврат МЛРасчет.СверитьПрогнозыРегистра(Таблицы);
    КонецФункции' | Add-Content "$work/extension/Ext/ExternalConnectionModule.bsl" -Encoding UTF8
}
if ($Recovery) { . "$PSScriptRoot/inject.ps1" }
Invoke-TestDesigner create @('CREATEINFOBASE', "File=""$work/db"";")
Invoke-TestDesigner load @('DESIGNER', '/F', "$work/db", '/LoadConfigFromFiles', "$work/cf", '/UpdateDBCfg')
if ($Upgrade) { . "$PSScriptRoot/upgrade.ps1" }
Invoke-TestDesigner extension @('DESIGNER', '/F', "$work/db", '/LoadConfigFromFiles', "$work/extension", '-Extension', 'ПрогнозОттока', '/UpdateDBCfg')
if ($Recovery) { & "$PSScriptRoot/recovery.ps1" -Work $work -Platform $exe; return }
$connector = New-Object -ComObject V85.COMConnector
$pw = [guid]::NewGuid().ToString('N') + 'Z!1'
$connection = "File=""$work/db"";"
$db = $connector.Connect($connection)
if ($Upgrade) {
    $result = $db.GetType().InvokeMember('ПроверитьПереход','InvokeMethod',$null,$db,@())
    if ($result -ne 'OK') { throw 'Upgrade' }
    'OK upgrade 1.0 -> 1.1 old=40 new=10001'
    return
}
if ($Load) { . "$PSScriptRoot/load.ps1"; return }
$db.GetType().InvokeMember('СоздатьПользователей','InvokeMethod',$null,$db,@($pw))
if ($Workbook) {
    $tables = $db.GetType().InvokeMember('ПрочитатьИсторию','InvokeMethod',$null,$db,@($Workbook))
    $db.GetType().InvokeMember('ПроверитьИсторию','InvokeMethod',$null,$db,(,$tables))
    return
}
if ($Shadow) {
    $db.GetType().InvokeMember('ПроверитьТеневойРежим','InvokeMethod',$null,$db,@())
    $reader = $connector.Connect($connection + "Usr=Monitor;Pwd=$pw;")
    $json = $reader.GetType().InvokeMember('МЛПоказателиМониторинга','InvokeMethod',$null,$reader,@())
    $rows = @($json | ConvertFrom-Json | ForEach-Object { $_ })
    if ($rows.Count -ne 2 -or ($rows | Measure-Object -Property ЧислоПрогнозов -Sum).Sum -ne 40) { throw 'Dashboard mismatch' }
    $json | Set-Content "$work/monitor.json" -Encoding UTF8
    return
}
$method = if ($Pipeline) { 'ПроверитьПубликацию' } else { 'ЗаполнитьСтенд' }
$db.GetType().InvokeMember($method,'InvokeMethod',$null,$db,@())
$monitor = $connector.Connect($connection + "Usr=Monitor;Pwd=$pw;")
$count = $monitor.GetType().InvokeMember('МЛСчетМониторинга','InvokeMethod',$null,$monitor,@())
$expectedCount = if ($Pipeline) { 1 } else { 0 }
if ($count -ne $expectedCount) { throw "Monitor rows $count vs $expectedCount" }
"Monitor rows=$count"
foreach ($user in 'Anna','Boris','Empty') {
    $session = $connector.Connect($connection + "Usr=$user;Pwd=$pw;")
    $answer = $session.GetType().InvokeMember('ДоступныеКлиенты','InvokeMethod',$null,$session,@())
    $expected = @{Anna="2:2/1:1/1"; Boris="1:2/0:0/0"; Empty="0:0/0:0/0"}
    if ($Pipeline) { $expected = @{Anna="1:10/1:10/1"; Boris="1:1/0:0/0"; Empty="0:0/0:0/0"} }
    if ($answer -ne $expected[$user]) { throw "Access check failed for $user = $answer" }
    "$user $answer"
}
# The file-based test infobase uses the sequential registration log.
$catalog = Get-Content "$work/db/1Cv8Log/*.lgf" -Encoding UTF8
$events = Get-Content "$work/db/1Cv8Log/*.lgp" -Encoding UTF8
$actor = $catalog | Select-String '^\{1,[^,]+,"Anna",(\d+)\}'
if (!$actor) { throw 'Anna is missing from the event log' }
foreach ($name in 'ML.Назначение','ML.Контакт') {
    $entry = $catalog | Select-String ('^\{4,"' + [regex]::Escape($name) + '",(\d+)\}')
    if (!$entry) { throw "Missing event type $name" }
    $id = $entry.Matches[0].Groups[1].Value
    $userId = if ($name -eq 'ML.Контакт') { $actor.Matches[0].Groups[1].Value } else { '\d+' }
    $records = @($events | Select-String "^\{[^}]+\},$userId,\d+,\d+,\d+,$id,I,")
    if ($records.Count -ne 1) { throw "Expected one $name event, found $($records.Count)" }
    "$name OK"
}

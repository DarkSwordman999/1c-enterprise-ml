param([Parameter(Mandatory)][string]$Platform, [switch]$Pipeline)
$ErrorActionPreference = 'Stop'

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
Get-Content "$PSScriptRoot/Checks.bsl","$root/tests/automation/Fixture.bsl" -Encoding UTF8 | Set-Content "$work/extension/Ext/ExternalConnectionModule.bsl" -Encoding UTF8
Invoke-TestDesigner create @('CREATEINFOBASE', "File=""$work/db"";")
Invoke-TestDesigner load @('DESIGNER', '/F', "$work/db", '/LoadConfigFromFiles', "$work/cf", '/UpdateDBCfg')
Invoke-TestDesigner extension @('DESIGNER', '/F', "$work/db", '/LoadConfigFromFiles', "$work/extension", '-Extension', 'ПрогнозОттока', '/UpdateDBCfg')
$connector = New-Object -ComObject V85.COMConnector
$pw = [guid]::NewGuid().ToString('N') + 'Z!1'
$connection = "File=""$work/db"";"
$db = $connector.Connect($connection)
$db.GetType().InvokeMember('СоздатьПользователей','InvokeMethod',$null,$db,@($pw))
$method = if ($Pipeline) { 'ПроверитьПубликацию' } else { 'ЗаполнитьСтенд' }
$db.GetType().InvokeMember($method,'InvokeMethod',$null,$db,@())
foreach ($user in 'Anna','Boris','Empty') {
    $session = $connector.Connect($connection + "Usr=$user;Pwd=$pw;")
    $answer = $session.GetType().InvokeMember('ДоступныеКлиенты','InvokeMethod',$null,$session,@())
    $expected = @{Anna="2:2/1:1/1"; Boris="1:2/0:0/0"; Empty="0:0/0:0/0"}
    if ($Pipeline) { $expected = @{Anna="1:10/1:10/1"; Boris="1:1/0:0/0"; Empty="0:0/0:0/0"} }
    if ($answer -ne $expected[$user]) { throw "Access check failed for $user = $answer" }
    "$user $answer"
}

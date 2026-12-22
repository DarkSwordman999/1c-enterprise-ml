param([Parameter(Mandatory)][string]$Platform, [switch]$BuildOnly)
$ErrorActionPreference = 'Stop'

$exe = (Resolve-Path $Platform).Path
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$work = Join-Path $env:TEMP ("jobs-" + [guid]::NewGuid())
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
Invoke-TestDesigner create @('CREATEINFOBASE', "File=""$work/db"";")
Invoke-TestDesigner load @('DESIGNER', '/F', "$work/db", '/LoadConfigFromFiles', "$work/cf", '/UpdateDBCfg')
Invoke-TestDesigner extension @('DESIGNER', '/F', "$work/db", '/LoadConfigFromFiles', "$work/extension", '-Extension', 'ПрогнозОттока', '/UpdateDBCfg')
Invoke-TestDesigner export @('DESIGNER', '/F', "$work/db", '/DumpCfg', "$work/ПрогнозОттока.cfe", '-Extension', 'ПрогнозОттока')
Invoke-TestDesigner reload @('DESIGNER', '/F', "$work/db", '/LoadCfg', "$work/ПрогнозОттока.cfe", '-Extension', 'ПрогнозОттока', '/UpdateDBCfg')
Invoke-TestDesigner apply @('DESIGNER', '/F', "$work/db", '/CheckCanApplyConfigurationExtensions', '-Extension', 'ПрогнозОттока')
Invoke-TestDesigner check @('DESIGNER', '/F', "$work/db", '/CheckConfig', '-Extension','ПрогнозОттока','-Server','-ThinClient','-HandlersExistence')
if ($BuildOnly) { Get-FileHash "$work/ПрогнозОттока.cfe"; return }
New-Item "$work/extension/Ext" -ItemType Directory -Force | Out-Null
Copy-Item "$PSScriptRoot/Client.bsl" "$work/extension/Ext/ManagedApplicationModule.bsl"
Get-Content "$PSScriptRoot/Checks.bsl","$PSScriptRoot/Fixture.bsl" -Encoding UTF8 | Add-Content "$work/extension/CommonModules/МЛРасчет/Ext/Module.bsl" -Encoding UTF8
$xml = "$work/extension/CommonModules/МЛРасчет.xml"
(Get-Content $xml -Raw -Encoding UTF8).Replace("<ServerCall>false", "<ServerCall>true") | Set-Content $xml -Encoding UTF8
Invoke-TestDesigner testload @('DESIGNER', '/F', "$work/db", '/LoadConfigFromFiles', "$work/extension", '-Extension', 'ПрогнозОттока', '/UpdateDBCfg')
$client = Start-Process -FilePath $exe -ArgumentList @('ENTERPRISE','/F',"`"$work/db`"",'/C','TestJobs','/DisableStartupDialogs','/Out',"`"$work/client.log`"") -WindowStyle Hidden -PassThru
if (!$client.WaitForExit(110000)) {
    $client.Kill()
    throw "Timeout: $work"
}
$events = Get-Content "$work/db/1Cv8Log/*.lgp" -Encoding UTF8
$result = $events | Select-String 'OK schedule=1 versions=2 accepted=1 predictions=10 rollback=OK'
if (!$result) { $events | Select-Object -Last 24; throw 'Integration check failed' }
$result.Line

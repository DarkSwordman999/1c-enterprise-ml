param(
    [Parameter(Mandatory)][string]$Platform,
    [Parameter(Mandatory)][string]$Archive,
    [Parameter(Mandatory)][string]$Output
)
$ErrorActionPreference = 'Stop'
if ([Environment]::Is64BitProcess) { throw 'Run with 32-bit Windows PowerShell for V85.COMConnector' }
$exe = (Resolve-Path -LiteralPath $Platform).Path
$zip = (Resolve-Path -LiteralPath $Archive).Path
if ((Get-FileHash -LiteralPath $zip).Hash -ne '6EDDC5EE9CAEF771CC3AD9693BA2E473D9D00F665A55107AB6228901E002E1AD') {
    throw 'Expected the original UT 11.5.22.77 demo archive'
}
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$work = (New-Item -ItemType Directory -Path (Join-Path $Output ("ut-" + [guid]::NewGuid()))).FullName
"Output: $work"
$env:TEMP = $env:TMP = (New-Item -ItemType Directory "$work/temp").FullName
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::ExtractToDirectory($zip, "$work/db")
Copy-Item "$root/src/extension" "$work/extension" -Recurse
$module = "$work/extension/CommonModules/МЛРасчет/Ext/Module.bsl"
Get-Content "$root/src/model/LogisticRegression.bsl","$root/src/metrics/RankingMetrics.bsl","$root/src/extension/CommonModules/МЛРасчет/Ext/Module.bsl" -Encoding UTF8 |
    Set-Content $module -Encoding UTF8
. "$root/tests/append-features.ps1"
Get-Content "$root/src/ut/Sales.bsl" -Encoding UTF8 | Add-Content $module -Encoding UTF8
$language = "$work/extension/Languages/Русский.xml"
(Get-Content $language -Encoding UTF8 -Raw).Replace('2c5cb524-6886-47f8-9b74-dbc926815716','0663bf5b-bcba-4a40-a862-a0b3baa2d884') |
    Set-Content $language -Encoding UTF8

. "$PSScriptRoot/bind.ps1"
function Invoke-UtDesigner([string]$Stage, [string]$Options, [string]$Database = "db") {
    $log = "$work/$Stage.log"
    $arguments = 'DESIGNER /F "' + $work + '/' + $Database + '" /N "Администратор (ФедоровБМ)" /DisableStartupDialogs /DisableSplash /Out "' + $log + '" ' + $Options
    $process = Start-Process $exe -ArgumentList $arguments -WindowStyle Hidden -Wait -PassThru
    if ($process.ExitCode -ne 0) { Get-Content $log -Tail 10 -Encoding UTF8; throw $Stage }
    "$Stage OK"
}

$load = '/LoadConfigFromFiles "' + $work + '/extension" -Extension ПрогнозОттока /UpdateDBCfg'
Invoke-UtDesigner load $load
Invoke-UtDesigner apply '/CheckCanApplyConfigurationExtensions -Extension ПрогнозОттока'
Invoke-UtDesigner export ('/DumpCfg "' + $work + '/ПрогнозОттока-УТ.cfe" -Extension ПрогнозОттока')
Get-FileHash "$work/ПрогнозОттока-УТ.cfe"
# Validate the exact distributable on a second pristine copy before injecting test code.
[IO.Compression.ZipFile]::ExtractToDirectory($zip, "$work/reload-db")
Invoke-UtDesigner reload ('/LoadCfg "' + $work + '/ПрогнозОттока-УТ.cfe" -Extension ПрогнозОттока /UpdateDBCfg') 'reload-db'
Invoke-UtDesigner reapply '/CheckCanApplyConfigurationExtensions -Extension ПрогнозОттока' 'reload-db'
# The test entry point must never enter the exported CFE.
New-Item -ItemType Directory "$work/extension/Ext" -Force | Out-Null
Get-Content "$PSScriptRoot/Check.bsl","$PSScriptRoot/Access.bsl","$root/tests/access/Monitor.bsl" -Encoding UTF8 |
    Set-Content "$work/extension/Ext/ExternalConnectionModule.bsl" -Encoding UTF8
'Процедура МЛТестМаршрутаУТ() Экспорт
    СоздатьЗадачиПоПрогнозам("test-rls", ''20260101'');
    СоздатьЗадачиПоПрогнозам("test-rls", ''20260101'');
КонецПроцедуры' | Add-Content $module -Encoding UTF8
Invoke-UtDesigner test $load
$connector = New-Object -ComObject V85.COMConnector
$db = $connector.Connect("File=""$work/db"";Usr=""Администратор (ФедоровБМ)"";")
$answer = $db.GetType().InvokeMember('МЛПроверитьДемоУТ','InvokeMethod',$null,$db,@())
$answer
if ($answer -notmatch '^train=23 control=25 score=26 accepted=Нет ') { throw 'Unexpected UT result' }
$count = $db.GetType().InvokeMember('МЛСчетМониторинга','InvokeMethod',$null,$db,@())
if ($count -ne 1) { throw "UT monitor expected one version, got $count" }
"UT monitor rows=$count"
$pw = [guid]::NewGuid().ToString("N") + "Z!1"
$setup = $db.GetType().InvokeMember('МЛНазначитьДемоРоли','InvokeMethod',$null,$db,@($pw))
if ($setup -ne 'OK') { throw 'Test role setup failed' }
foreach ($user in 'Продажи (ВасечкинИИ)','Продажи (ГладилинаВМ)') {
    $session = $connector.Connect("File=""$work/db"";Usr=""$user"";Pwd=$pw;")
    $visible = $session.GetType().InvokeMember('МЛПрочитатьНазначениеУТ','InvokeMethod',$null,$session,@())
    $expected = if ($user -eq 'Продажи (ВасечкинИИ)') { '1:1/1/1' } else { '1:2/0/0' }
    if ($visible -ne $expected) { throw "UT access mismatch $visible vs $expected" }
    "RLS OK $visible"
}

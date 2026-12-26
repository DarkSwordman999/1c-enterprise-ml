param([Parameter(Mandatory)][string]$Platform,[Parameter(Mandatory)][string]$Output,
    [string]$Workbook,[string]$Slices,[switch]$ExtractOnly)
$ErrorActionPreference = 'Stop'
if ([Environment]::Is64BitProcess) { throw 'Use 32-bit Windows PowerShell for V85.COMConnector' }
if ([bool]$Workbook -eq [bool]$Slices -or ($ExtractOnly -and !$Workbook)) {
    throw 'Specify either -Workbook or -Slices. Extraction requires -Workbook.'
}
$exe = (Resolve-Path $Platform).Path
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$work = (New-Item -ItemType Directory -Path (Join-Path $Output ("pilot-" + [guid]::NewGuid()))).FullName
"Output: $work"
$env:TEMP = $env:TMP = (New-Item -ItemType Directory "$work/temp").FullName
Copy-Item "$root/tests/automation/cf" "$work/cf" -Recurse
Copy-Item "$PSScriptRoot/Viewer.bsl" "$work/cf/Ext/ManagedApplicationModule.bsl" -Force
$cfg = "$work/cf/Configuration.xml"
(Get-Content $cfg -Raw -Encoding UTF8).Replace('ТестАвтоматизации','ПилотУдержания') | Set-Content $cfg -Encoding UTF8
$files = 'src/ML_ПрогнозОттока/Ext/ObjectModule.bsl','src/model/LogisticRegression.bsl','src/metrics/RankingMetrics.bsl','tests/model/Experiment.bsl','tests/model/Temporal.bsl','tests/pilot/Extract.bsl'
if (!$ExtractOnly) { $files += 'src/pilot/Pilot.bsl','src/pilot/ExperimentPlan.bsl','tests/pilot/Checks.bsl' }
$files | ForEach-Object {Get-Content "$root/$_" -Encoding UTF8; ''} |
    Set-Content "$work/cf/Ext/ExternalConnectionModule.bsl" -Encoding UTF8
function Invoke-TestDesigner([string]$Stage, [string[]]$Arguments) {
    $log = "$work/$Stage.log"
    $quoted = $Arguments | ForEach-Object { if ($_ -like "File=*" -or $_ -notmatch "\s") { $_ } else { '"' + $_ + '"' } }
    $process = Start-Process -FilePath $exe -ArgumentList ($quoted + @("/DisableStartupDialogs","/DisableSplash","/Out",('"' + $log + '"'))) -WindowStyle Hidden -Wait -PassThru
    if ($process.ExitCode -ne 0) { Get-Content $log -Encoding UTF8; throw $Stage }
}

Invoke-TestDesigner create @('CREATEINFOBASE', "File=""$work/db"";")
Invoke-TestDesigner load @('DESIGNER', '/F', "$work/db", '/LoadConfigFromFiles', "$work/cf", '/UpdateDBCfg')
$connector = New-Object -ComObject V85.COMConnector
$db = $connector.Connect("File=""$work/db"";")
if ($Workbook) {
    $book = (Resolve-Path -LiteralPath $Workbook).Path
    if ((Get-FileHash $book).Hash -ne 'BCBE73B35F5B7BABF197FB0CB983A11F5D9FF929078D4AA53D171B1F2DF2E980') { throw 'Workbook hash mismatch' }
    $Slices = "$work/slices.bin"
    $db.GetType().InvokeMember('ИзвлечьСрезыПилота','InvokeMethod',$null,$db,@($book,$Slices)) |
        Set-Content "$work/temporal.json" -Encoding UTF8
}
if ($ExtractOnly) { return }
$cache = (Resolve-Path -LiteralPath $Slices).Path
if ((Get-FileHash $cache).Hash -ne 'FAD8FDBEABD9A95FC6D673479A06468E04E0B68C96D893C2A84F610564CFD806') {
    throw 'Unexpected 1C slice file. Check the workbook, platform version and input order.'
}
if (!$Workbook) {
    $db.GetType().InvokeMember('СравнитьСохраненныеСрезы','InvokeMethod',$null,$db,@($cache)) |
        Set-Content "$work/temporal.json" -Encoding UTF8
}
$db.GetType().InvokeMember('ПроверитьПилот','InvokeMethod',$null,$db,@($cache,"$root/src/pilot/","$work/")) |
    Set-Content "$work/pilot.json" -Encoding UTF8
'OK pilot.json'

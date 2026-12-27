param([Parameter(Mandatory)][string]$Platform,[Parameter(Mandatory)][string]$Output,
    [Parameter(Mandatory)][string]$Transactions,[Parameter(Mandatory)][string]$Slices)
$ErrorActionPreference = 'Stop'
if ([Environment]::Is64BitProcess) { throw 'Use x86 Windows PowerShell' }
$cache = (Resolve-Path -LiteralPath $Slices).Path
$book = (Resolve-Path -LiteralPath $Transactions).Path
if ((Get-FileHash $book).Hash -ne '61FD6F7BF3497187A7EC0D9FF6A99B7568F1FE911A9F3665E02EFECD6B34ED07') { throw 'CDNOW hash mismatch' }
if ((Get-FileHash $cache).Hash -ne 'FAD8FDBEABD9A95FC6D673479A06468E04E0B68C96D893C2A84F610564CFD806') { throw 'Slices hash mismatch' }
$exe = (Resolve-Path $Platform).Path
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$work = (New-Item -ItemType Directory -Path (Join-Path $Output ("calibration-" + [guid]::NewGuid()))).FullName
"Output: $work"
$env:TEMP = $env:TMP = (New-Item -ItemType Directory "$work/temp").FullName
Copy-Item "$root/tests/automation/cf" "$work/cf" -Recurse
$cfg = "$work/cf/Configuration.xml"
(Get-Content $cfg -Raw -Encoding UTF8).Replace('ТестАвтоматизации','ПилотУдержания') | Set-Content $cfg -Encoding UTF8
$files = 'src/ML_ПрогнозОттока/Ext/ObjectModule.bsl','src/model/LogisticRegression.bsl','src/metrics/RankingMetrics.bsl','tests/model/Experiment.bsl','tests/model/Temporal.bsl','tests/calibration/Checks.bsl'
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
$db.GetType().InvokeMember('ПроверитьКалибровку','InvokeMethod',$null,$db,@($cache,$book)) |
    Set-Content "$work/calibration.json" -Encoding UTF8
'OK calibration.json'

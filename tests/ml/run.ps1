param(
    [Parameter(Mandatory)][string]$Platform,
    [string]$Book,
    [switch]$Compare,
    [switch]$Temporal
)
$ErrorActionPreference = 'Stop'
if ([Environment]::Is64BitProcess) { throw 'Запустите 32-разрядный Windows PowerShell для V85.COMConnector.' }
if ($Temporal -and $Compare) { throw "Выберите один режим сравнения" }
if (($Compare -or $Temporal) -and !$Book) { throw "Для сравнения укажите -Book" }
$exe = (Resolve-Path -LiteralPath $Platform).Path
if ($Book) {
    $Book = (Resolve-Path -LiteralPath $Book).Path
    if ((Get-FileHash -LiteralPath $Book).Hash -ne 'bcbe73b35f5b7babf197fb0cb983a11f5d9ff929078d4aa53d171b1f2df2e980') {
        throw 'Контрольная сумма книги не совпала.'
    }
}
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$work = Join-Path $env:TEMP ("retail-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path "$work/cf/Ext" -Force | Out-Null
Write-Output "Output: $work"
Copy-Item "$root/tests/p0/cf/Languages" "$work/cf" -Recurse
Copy-Item "$root/tests/p0/cf/Ext/ClientApplicationInterface.xml" "$work/cf/Ext"
[xml]$config = Get-Content "$root/tests/p0/cf/Configuration.xml" -Raw -Encoding UTF8
$children = $config.MetaDataObject.Configuration.ChildObjects
$module = $children.SelectSingleNode("*[local-name()='CommonModule']")
$null = $children.RemoveChild($module)
$config.Save("$work/cf/Configuration.xml")
$files = @(
    'src/ML_ПрогнозОттока/Ext/ObjectModule.bsl'
    'src/metrics/RankingMetrics.bsl'
    'tests/ml/Checks.bsl'
    'tests/metrics/Checks.bsl'
    'src/model/LogisticRegression.bsl'
    'tests/model/Checks.bsl'
    'tests/model/Experiment.bsl'
    'tests/model/Temporal.bsl'
)
$files | ForEach-Object { Get-Content "$root/$_" -Encoding UTF8 } |
    Set-Content "$work/cf/Ext/ExternalConnectionModule.bsl" -Encoding UTF8

function Invoke-TestDesigner([string]$Stage, [string[]]$Arguments) {
    $log = "$work/$Stage.log"
    & $exe @Arguments /DisableStartupDialogs /Out $log | Out-Null
    if ($LASTEXITCODE -ne 0) { throw (Get-Content $log -Raw -Encoding UTF8) }
}
Invoke-TestDesigner create @('CREATEINFOBASE', "File=""$work/db"";")
Invoke-TestDesigner load @('DESIGNER', '/F', "$work/db", '/LoadConfigFromFiles', "$work/cf", '/UpdateDBCfg')
Invoke-TestDesigner check @('DESIGNER', '/F', "$work/db", '/CheckConfig', '-ExternalConnection')
$connector = New-Object -ComObject V85.COMConnector
$db = $connector.Connect("File=""$work/db"";")
foreach ($method in 'ПроверитьКонвейер','ПроверитьМетрики','ПроверитьЛогРегрессию') {
    $result = $db.GetType().InvokeMember($method, 'InvokeMethod', $null, $db, @())
    if ($result -ne 'OK') { throw "$method failed" }
    Write-Output "$method OK"
}
if ($Book) {
    $method = if ($Temporal) { 'СравнитьПоДатам' } elseif ($Compare) { 'СравнитьНаКниге' } else { 'ПроверитьКнигу' }
    $db.GetType().InvokeMember($method, 'InvokeMethod', $null, $db, @($Book)) |
        Tee-Object -FilePath "$work/metrics.txt"
}

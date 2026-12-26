[CmdletBinding(DefaultParameterSetName='Run')]
param(
    [Parameter(Mandatory,ParameterSetName='Run')][string]$Platform,
    [Parameter(Mandatory,ParameterSetName='Run')][string]$Slices,
    [Parameter(Mandatory,ParameterSetName='Run')][string]$Output,
    [Parameter(Mandatory,ParameterSetName='Verify')][string]$PilotDirectory
)
$ErrorActionPreference = 'Stop'
if ($PSCmdlet.ParameterSetName -eq 'Run') {
    if ([Environment]::Is64BitProcess) { throw 'Use x86 Windows PowerShell' }
    $folder = New-Item -ItemType Directory -Path (Join-Path $Output ([guid]::NewGuid().ToString()))
    & "$PSScriptRoot/access/run.ps1" -Platform $Platform -Load
    & "$PSScriptRoot/pilot/run.ps1" -Platform $Platform -Slices $Slices -Output $folder.FullName
    $runs = @(Get-ChildItem $folder.FullName -Directory -Filter 'pilot-*')
    if ($runs.Count -ne 1) { throw 'Expected one new pilot directory' }
    $PilotDirectory = $runs[0].FullName
}
foreach ($item in 'pilot/pilot.json','load/temporal.json') {
    $expected = Join-Path "$PSScriptRoot/../docs/results" $item
    $actual = Join-Path $PilotDirectory (Split-Path $item -Leaf)
    $reference = [IO.File]::ReadAllText($expected).Replace("`r`n","`n").TrimEnd()
    $observed = [IO.File]::ReadAllText($actual).Replace("`r`n","`n").TrimEnd()
    if (!$reference -or $reference -cne $observed) { throw "Regression: $actual differs from $expected" }
    "OK $item"
}

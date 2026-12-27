[CmdletBinding(DefaultParameterSetName='Backup')]
param(
    [Parameter(Mandatory)][string]$Platform,
    [Parameter(Mandatory)][string]$Output,
    [Parameter(Mandatory,ParameterSetName='Backup')][string]$Database,
    [Parameter(Mandatory,ParameterSetName='Restore')][string]$Backup,
    [Parameter(Mandatory,ParameterSetName='Restore')][ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$Sha256,
    [string]$User
)
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath $Platform).Path
$folder = (New-Item -ItemType Directory -Path (Join-Path $Output ("snapshot-" + [guid]::NewGuid()))).FullName
function Invoke-DesignerStage([string]$Name,[string]$Arguments) {
    $log = Join-Path $folder "$Name.log"
    $options = $Arguments + ' /DisableStartupDialogs /DisableSplash /Out "' + $log + '"'
    $process = Start-Process -FilePath $exe -ArgumentList $options -WindowStyle Hidden -PassThru -Wait
    if ($process.ExitCode -ne 0) { throw "$Name failed. See $log" }
}
if ($User -match '["\r\n]') { throw 'Invalid user' }
$auth = if ($User) { ' /N "' + $User + '"' } else { '' }
if ($PSCmdlet.ParameterSetName -eq 'Backup') {
    $source = (Resolve-Path -LiteralPath $Database).Path
    if (!(Test-Path -LiteralPath "$source/1Cv8.1CD" -PathType Leaf)) { throw 'File database required' }
    $dt = Join-Path $folder 'snapshot.dt'
    Invoke-DesignerStage dump ('DESIGNER /F "' + $source + '"' + $auth + ' /DumpIB "' + $dt + '"')
    if (!(Get-Item -LiteralPath $dt).Length) { throw 'Empty backup' }
    $hash = (Get-FileHash -LiteralPath $dt -Algorithm SHA256).Hash
    $hash | Set-Content -LiteralPath "$dt.sha256" -Encoding ASCII
    [pscustomobject]@{Backup=$dt;Sha256=$hash}
} else {
    $dt = (Resolve-Path -LiteralPath $Backup).Path
    if ((Get-FileHash -LiteralPath $dt -Algorithm SHA256).Hash -ne $Sha256) { throw 'Backup hash mismatch' }
    $target = Join-Path $folder 'restored'
    Invoke-DesignerStage create ('CREATEINFOBASE "File=""' + $target + '"";"')
    Invoke-DesignerStage restore ('DESIGNER /F "' + $target + '" /RestoreIB "' + $dt + '"')
    if (!(Test-Path -LiteralPath "$target/1Cv8.1CD")) { throw 'Restore missing' }
    [pscustomobject]@{Database=$target;Sha256=$Sha256}
}

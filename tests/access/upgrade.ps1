$revision = '19209c4c8127283fe84f7e818fe8eceed8f7c185'
git -C $root archive --format=zip --output="$work/prior.zip" $revision src/extension src/model src/metrics src/ML_ПрогнозОттока
if ($LASTEXITCODE) { throw 'Fetch the v1.0.0 commit first' }
Expand-Archive -LiteralPath "$work/prior.zip" -DestinationPath "$work/prior"
$old = "$work/prior/src/extension"
Copy-Item "$work/extension/Ext" "$old/Ext" -Recurse -Force
$modulePath = "$old/CommonModules/МЛРасчет/Ext/Module.bsl"
$modules = foreach ($file in $files) { Get-Content "$work/prior/$file" -Encoding UTF8 }
$modules | Set-Content $modulePath -Encoding UTF8
& {
    $root = "$work/prior"
    $work = "$root/src"
    . "$PSScriptRoot/../append-features.ps1"
}
Invoke-TestDesigner prior @('DESIGNER','/F',"$work/db",'/LoadConfigFromFiles',$old,'-Extension','ПрогнозОттока','/UpdateDBCfg')
& "$PSHOME/powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot/worker.ps1" -Database "$work/db" -Stage Seed
if ($LASTEXITCODE) { throw 'Prior fixture failed' }
Get-Content "$PSScriptRoot/Upgrade.bsl" -Encoding UTF8 | Add-Content "$work/extension/Ext/ExternalConnectionModule.bsl" -Encoding UTF8

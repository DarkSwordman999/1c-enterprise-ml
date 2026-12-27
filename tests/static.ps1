# Offline checks only. The licensed 1C runtime is tested separately.
$ErrorActionPreference = 'Stop'
Push-Location "$PSScriptRoot/.."
try {
    $files = @(git -c core.quotepath=false ls-files)
    if ($LASTEXITCODE -or !$files.Count) { throw 'Expected a Git checkout' }
    foreach ($path in $files) {
        if ($path -match '\.(dt|1cd|cfe|xlsx|lic|bin)$') { throw "Local artifact tracked: $path" }
        if ($path -like '*.xml') {
            $settings = [Xml.XmlReaderSettings]::new()
            $settings.DtdProcessing = 'Prohibit'
            $reader = [Xml.XmlReader]::Create((Resolve-Path -LiteralPath $path).Path,$settings)
            try { while ($reader.Read()) {} } finally { $reader.Dispose() }
        }
        if ($path -like '*.ps1') {
            $parseErrors = $null
            $null = [Management.Automation.Language.Parser]::ParseFile((Resolve-Path -LiteralPath $path).Path,[ref]$null,[ref]$parseErrors)
            if ($parseErrors.Count) { throw "$path $parseErrors" }
        }
        if ($path -like '*.json') { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable | Out-Null }
    }
    $module = Get-Content 'src/extension/CommonModules/МЛРасчет/Ext/Module.bsl' -Raw
    if ($module -notmatch 'Функция\s+КонтактыРазрешены\(\)\s+Возврат\s+Ложь;\s+КонецФункции') { throw 'Shadow policy changed' }
    $pilot = Get-Content docs/results/pilot/pilot.json -Raw | ConvertFrom-Json
    $series = (Get-Content docs/results/load/temporal.json -Raw | ConvertFrom-Json).Контроль
    if ($series.Count -ne 4) { throw 'Expected four dates' }
    foreach ($name in 'Давность','Регрессия') {
        $rows = @($pilot.Отбор | Where-Object Стратегия -eq $name)
        if ($rows.Count -ne 5) { throw "Missing $name" }
        $hits = $slots = 0
        foreach ($i in 0..3) {
            $rank = if ($name -eq 'Регрессия') { $series[$i].Модель4.Регрессия } else { $series[$i].Давность }
            if ($rank.УшлоВГруппе -ne $rows[$i].Найдено -or $rank.РазмерГруппы -ne $rows[$i].Звонки) { throw "$name month $i" }
            $hits += $rank.УшлоВГруппе
            $slots += $rank.РазмерГруппы
        }
        if ($hits -ne $rows[4].Найдено -or $slots -ne 859 -or [math]::Abs($hits/$slots - $rows[4].Precision) -gt 1e-10) { throw "$name aggregate" }
    }
    $cal = Get-Content docs/results/calibration.json -Raw | ConvertFrom-Json
    if ($cal.Retail.Count -ne 4 -or $cal.TrainCD -ne 4195) { throw 'Calibration inputs' }
    foreach ($i in 0..3) {
        if ([math]::Abs($cal.Retail[$i].Brier - $series[$i].Модель4.Brier) -gt 1e-10) { throw "Brier $i" }
    }
    foreach ($sample in ($cal.Retail + @($cal.TransferCD,$cal.RefitCD))) {
        $errorSum = $count = $events = 0
        if ($sample.Bins.Count -ne 10) { throw 'Expected ten bins' }
        foreach ($i in 0..9) {
            $bin = $sample.Bins[$i]
            if ($bin.Bin -ne $i -or $bin.N -lt 0) { throw 'Invalid bin' }
            if (!$bin.N) { continue }
            if ($null -eq $bin.Observed -or $null -eq $bin.Predicted -or $bin.Observed -lt 0 -or $bin.Observed -gt 1 -or
                $bin.Predicted -lt $i/10 -or $bin.Predicted -gt ($i+1)/10) { throw 'Invalid probability' }
            $count += $bin.N
            $events += $bin.N * $bin.Observed
            $errorSum += $bin.N * [math]::Abs($bin.Observed - $bin.Predicted)
        }
        if ($count -ne $sample.Ranking.Всего -or [math]::Abs($events - $sample.Ranking.ВсегоУшло) -gt 1e-6 -or
            [math]::Abs($sample.ECE - $errorSum/$count) -gt 1e-10) { throw 'Calibration mismatch' }
    }
    foreach ($link in [regex]::Matches((Get-Content README.md -Raw),'\]\(([^)#?]+)')) {
        $target = [uri]::UnescapeDataString($link.Groups[1].Value)
        if ($target -notmatch '^https?://' -and $files -cnotcontains $target) { throw "Untracked README link $target" }
    }
    'OK metadata, PowerShell, JSON, shadow policy, pilot totals and README links'
} finally { Pop-Location }

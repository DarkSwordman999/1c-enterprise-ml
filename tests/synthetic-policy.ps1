# Only in an isolated synthetic fixture, never before CFE export.
$fixtureModule = "$work/extension/CommonModules/МЛРасчет/Ext/Module.bsl"
$fixtureText = Get-Content $fixtureModule -Raw -Encoding UTF8
$fixtureText.Replace('МинимумКласса = 20;', 'МинимумКласса = 1;').Replace('Если КонтактыРазрешены() Тогда', 'Если Истина Тогда').TrimEnd() |
    Set-Content $fixtureModule -Encoding UTF8

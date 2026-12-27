# Only instrument the temporary test copy. The release module has no crash switch.
$target = "$work/extension/CommonModules/МЛРасчет/Ext/Module.bsl"
$source = Get-Content -LiteralPath $target -Raw -Encoding UTF8
$needle = 'Прогнозы.Очистить();'
if ($source.Split([string[]]@($needle),[StringSplitOptions]::None).Count -ne 2) { throw 'Chunk hook missing' }
$hook = @"
Прогнозы.Очистить();
Если Авария Тогда
    ЗаписьЖурналаРегистрации("ML.TestCheckpoint", УровеньЖурналаРегистрации.Информация, , , "CHUNK5000");
    Предел = ТекущаяУниверсальнаяДата() + 60;
    Пока ТекущаяУниверсальнаяДата() < Предел Цикл
    КонецЦикла;
    ВызватьИсключение "Timeout";
КонецЕсли;
"@
$source = $source.Replace('Процедура ВыполнитьПоРасписанию()','Процедура ВыполнитьПоРасписанию(Авария = Ложь)')
$source = $source.Replace('ОбработатьПакет(СтрокаОчереди.Отсечка);','ОбработатьПакет(СтрокаОчереди.Отсечка, Авария);')
$source = $source.Replace('Процедура ОбработатьПакет(Отсечка)','Процедура ОбработатьПакет(Отсечка, Авария = Ложь)')
$source.Replace($needle,$hook) | Set-Content -LiteralPath $target -Encoding UTF8
Get-Content "$PSScriptRoot/Recovery.bsl" -Encoding UTF8 | Add-Content "$work/extension/Ext/ExternalConnectionModule.bsl" -Encoding UTF8

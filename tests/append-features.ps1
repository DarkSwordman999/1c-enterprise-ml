# Compile the same feature functions used by the historical workbook replay.
$source = Get-Content "$root/src/ML_ПрогнозОттока/Ext/ObjectModule.bsl" -Raw -Encoding UTF8
$start = $source.IndexOf('Функция НовыйСрез(')
$end = $source.IndexOf('Процедура ПрочитатьЛист(')
if ($start -lt 0 -or $end -le $start) { throw 'Feature extraction block missing' }
$source.Substring($start, $end - $start) |
    Add-Content "$work/extension/CommonModules/МЛРасчет/Ext/Module.bsl" -Encoding UTF8

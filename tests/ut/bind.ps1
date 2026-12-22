$ext = "$work/extension"
New-Item -ItemType Directory -Force "$ext/Catalogs" | Out-Null
Copy-Item "$root/src/ut/Пользователи.xml" "$ext/Catalogs/"
Copy-Item "$root/src/ut/ТекущийПользователь.xml" "$ext/SessionParameters/"
function Update-UtText($file,$before,$after) {
    $text = Get-Content -LiteralPath $file -Encoding UTF8 -Raw
    if (!$text.Contains($before)) { throw "Missing binding in $file" }
    $text.Replace($before,$after).TrimEnd() | Set-Content -LiteralPath $file -Encoding UTF8
}
Update-UtText "$ext/Configuration.xml" '<SessionParameter>МЛПользователь</SessionParameter>' '<SessionParameter>ТекущийПользователь</SessionParameter>'
Update-UtText "$ext/Configuration.xml" '<InformationRegister>МЛПакеты</InformationRegister>' '<Catalog>Пользователи</Catalog><InformationRegister>МЛПакеты</InformationRegister>'
Update-UtText "$ext/Roles/МЛМенеджер/Ext/Rights.xml" '&amp;МЛПользователь' '&amp;ТекущийПользователь'
foreach ($file in 'Tasks/МЛСвязатьсяСКлиентом.xml','BusinessProcesses/МЛУдержание.xml','InformationRegisters/МЛОтветственные.xml') {
    [xml]$xml = Get-Content "$ext/$file" -Encoding UTF8 -Raw
    $type = $xml.SelectSingleNode("//*[local-name()='Properties'][*[local-name()='Name']='Менеджер']/*[local-name()='Type']")
    if (!$type -or $type.InnerText -notmatch 'string') { throw "Invalid manager type in $file" }
    $type.RemoveAll()
    $node = $xml.CreateElement('v8','Type','http://v8.1c.ru/8.1/data/core')
    $node.InnerText = 'cfg:CatalogRef.Пользователи'
    [void]$type.AppendChild($node)
    $xml.Save("$ext/$file")
}
Update-UtText $module 'О.Менеджер <> """"' 'О.Менеджер <> ЗНАЧЕНИЕ(Справочник.Пользователи.ПустаяСсылка)'
Update-UtText "$ext/ScheduledJobs/МЛПереобучение.xml" 'МЛРасчет.ВыполнитьПоРасписанию' 'МЛРасчет.МЛНедельныйРасчетУТ'

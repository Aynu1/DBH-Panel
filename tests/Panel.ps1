$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
Add-Type -AssemblyName PresentationFramework
$a=[Reflection.Assembly]::LoadFile("$root\dev\Roadside.exe")
$t=$a.GetType('Roadside')
$flags=[Reflection.BindingFlags]'Instance,NonPublic'
$obj=[Activator]::CreateInstance($t,$true)
$ui=$t.GetField('ui',$flags).GetValue($obj)
function Test-PanelButtons([string]$state,[string[]]$active,[string[]]$inactive){
    [object[]]$arguments=New-Object 'object[]' 1
    $arguments[0]=[string[]]$state.Split('|')
    $t.GetMethod('Update',$flags).Invoke($obj,$arguments)
    foreach ($b in $active) { if (!$ui.FindName($b).IsEnabled) {throw "$b disabled in $state"} }
    foreach ($b in $inactive) { if ($ui.FindName($b).IsEnabled) {throw "$b enabled in $state"} }
}
Test-PanelButtons 't|ready|1|85|50|100|100|Lada_C|0|0|88|host|1|0|0|0' @('Friend','Share','Plus','Bring','All') @('Self','Fuel')
Test-PanelButtons 't|ready|1|85|50|100|100|Lada_C|0|0|88|solo|0|0|0|0|0:1:3' @('Repair','Spares') @('Fuel')
if (!$ui.FindName('Car').Text.Contains('1/4')) {throw 'Tire counter is wrong'}
Test-PanelButtons 't|ready|1|85|50|100|100|Lada_C|0|0|88|solo|0|0|0|0|100:4:0' @('Repair') @('Spares','Fuel')
Test-PanelButtons 't|ready|2|65|80|60|-|Lada_C|1|0|88|host|1|1|0|1' @('Self','Share','Repair','Fuel','All') @('Friend','Plus','Fast','Bring')
Test-PanelButtons 't|ready|3|55|44|33|50|Lada_C|1|0|88|guest|0|0|0|0' @('Plus') @('Self','Friend','Share','All','Fuel')
Test-PanelButtons 't|ready|3|55|44|33|50|Lada_C|1|0|88|guest|0|1|0|0' @('Plus','All','Fuel') @('Friend','Share','Bring')
Test-PanelButtons 't|waiting|3|55|44|33|50|Lada_C|1|0|88|guest|0|1|1|0' @() @('All','Fuel','Repair','Plus')
Test-PanelButtons 't|crowd' @() @('Self','Friend','Share','All','Fuel','Plus')
'UI checks passed'

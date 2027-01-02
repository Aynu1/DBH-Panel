$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$env:LOCALAPPDATA=Join-Path $root ('dev\preferences-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path "$env:LOCALAPPDATA\RoadsideDBH" -Force | Out-Null
Add-Type -AssemblyName PresentationFramework
$a=[Reflection.Assembly]::LoadFile("$root\dev\Roadside.exe")
$t=$a.GetType('Roadside')
$flags=[Reflection.BindingFlags]'Instance,NonPublic'
$obj=[Activator]::CreateInstance($t,$true)
$ui=$t.GetField('ui',$flags).GetValue($obj)
$auto=$ui.FindName('AutoStart')
if (!$auto.IsChecked) {throw 'Default autostart'}
foreach ($enabled in $false,$true) {
    $auto.IsChecked=$enabled
    $auto.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    if ((Test-Path "$env:LOCALAPPDATA\RoadsideDBH\autostart.off") -eq $enabled) {throw 'Autostart marker'}
}
function Test-PanelButtons([string]$state,[string[]]$active,[string[]]$inactive){
    [object[]]$arguments=New-Object 'object[]' 1
    $arguments[0]=[string[]]$state.Split('|')
    $t.GetMethod('Update',$flags).Invoke($obj,$arguments)
    foreach ($b in $active) { if (!$ui.FindName($b).IsEnabled) {throw "$b disabled in $state"} }
    foreach ($b in $inactive) { if ($ui.FindName($b).IsEnabled) {throw "$b enabled in $state"} }
}
# Simulate a live game without a mod, with no reads or writes to live IPC files.
$temp=Join-Path $root ('dev\offline-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp | Out-Null
$t.GetField('folder',$flags).SetValue($obj,[string]$temp)
$t.GetField('gameBin',$flags).SetValue($obj,[string]$temp)
$t.GetField('nextGame',$flags).SetValue($obj,[long]::MaxValue)
$t.GetField('gamePid',$flags).SetValue($obj,1)
$t.GetField('pending',$flags).SetValue($obj,'test')
$t.GetField('command',$flags).SetValue($obj,'poll')
$t.GetField('sent',$flags).SetValue($obj,[long]-5000)
$t.GetMethod('Tick',$flags).Invoke($obj,@())
if($t.GetField('state',$flags).GetValue($obj) -ne 'missingmod'){throw 'Poll timeout did not identify a missing mod'}
foreach ($reason in 'missingmod','setup','loader','noanswer') {
    Test-PanelButtons "t|$reason" @('Install') @('Share','Boxes','Plus')
    if($ui.FindName('Install').Visibility -ne 'Visible' -or $ui.FindName('MapToggle').Visibility -ne 'Collapsed'){throw "No setup button for $reason"}
}
Test-PanelButtons 't|ready|1|85|50|100|100|Lada_C|0|0|88|host|1|0|0|0' @('Friend','Share','Plus','Bring','All') @('Self','Fuel','Boxes','Cargo','UndoBoxes')
if($ui.FindName('Install').Visibility -ne 'Collapsed' -or $ui.FindName('MapToggle').Visibility -ne 'Visible'){throw 'Connection did not restore navigation'}
Test-PanelButtons 't|ready|1-23|85|50|100|100|-|0|0|0|solo|0|0|0|0|-:-:-:0' @('Boxes') @('Cargo','UndoBoxes')
Test-PanelButtons 't|parcels:18:18|1-23|85|50|100|100|-|0|0|0|solo|0|0|0|0|-:-:-:1' @('Boxes','UndoBoxes') @('Cargo')
if (!$ui.FindName('Feedback').Text.Contains('18')) {throw 'Missing parcel count'}
Test-PanelButtons 't|ready|2-23|85|50|100|100|Lada_C|1|0|88|host|1|0|0|1|100:1:3:0' @('Cargo') @('Boxes','UndoBoxes','Spares')
Test-PanelButtons 't|ready|2-23|85|50|100|100|Lada_C|0|0|88|host|1|0|0|1|100:1:3:1' @('Cargo','Boxes','UndoBoxes','Spares') @('Fuel')
Test-PanelButtons 't|ready|3-23|85|50|100|100|Lada_C|0|0|88|guest|0|1|0|0|100:4:0:1' @('All') @('Boxes','Cargo','UndoBoxes')
Test-PanelButtons 't|ready|1|85|50|100|100|Lada_C|0|0|88|solo|0|0|0|0|0:1:3' @('Repair','Spares') @('Fuel')
if (!$ui.FindName('Car').Text.Contains('1/4')) {throw 'Tire counter is wrong'}
Test-PanelButtons 't|ready|1|85|50|100|100|Lada_C|0|0|88|solo|0|0|0|0|100:4:0' @('Repair') @('Spares','Fuel')
Test-PanelButtons 't|ready|2|65|80|60|-|Lada_C|1|0|88|host|1|1|0|1' @('Self','Share','Repair','Fuel','All') @('Friend','Plus','Fast','Bring')
Test-PanelButtons 't|ready|3|55|44|33|50|Lada_C|1|0|88|guest|0|0|0|0' @('Plus') @('Self','Friend','Share','All','Fuel')
Test-PanelButtons 't|ready|3|55|44|33|50|Lada_C|1|0|88|guest|0|1|0|0' @('Plus','All','Fuel') @('Friend','Share','Bring')
Test-PanelButtons 't|waiting|3|55|44|33|50|Lada_C|1|0|88|guest|0|1|1|0' @() @('All','Fuel','Repair','Plus')
Test-PanelButtons 't|crowd' @() @('Self','Friend','Share','All','Fuel','Plus')
'UI checks passed'
function Invoke-PanelClick([string]$name) {
    $ui.FindName($name).RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
}
Test-PanelButtons 't|ready|2-25|85|50|100|100|Lada_C|0|0|88|host|1|0|0|0|100:1:3:1:39:12:80' @('PaintOpen') @('PaintApply','PaintUndo')
Invoke-PanelClick 'PaintOpen'
Test-PanelButtons 't|ready|2-26|85|50|100|100|Lada_C|1|0|88|guest|0|0|0|0|100:1:3:1:39:12:80:FF0000:00FFFF' @('SampleColor') @('PaintApply','PaintUndo')
Test-PanelButtons 't|ready|2-26|85|50|100|100|Lada_C|1|0|88|guest|0|1|0|0|100:1:3:1:39:12:80:FF0000:00FFFF' @('PaintApply','PaintUndo','SpawnToggle','Overhaul') @('Spawn')
if ($ui.FindName('Swatches').Children.Count -ne 24) {throw 'Palette size'}
Invoke-PanelClick 'PaintRims'
Invoke-PanelClick 'SampleColor'
if ($ui.FindName('HexCode').Text -ne '#00FFFF') {throw 'Wrong sample'}
$ui.FindName('HexCode').Text='#zzz'
if ($ui.FindName('PaintApply').IsEnabled) {throw 'Invalid HEX accepted'}
$ui.FindName('HexCode').Text='0022aa'
if (!$ui.FindName('PaintApply').IsEnabled -or $ui.FindName('PreviewRims').Fill.Color.B -ne 170 -or $ui.FindName('PreviewBody').Fill.Color.R -ne 255) {throw 'Paint preview'}
if ($t.GetField('queue',$flags).GetValue($obj)) {throw 'Preview sent a command'}
Invoke-PanelClick 'PaintApply'
if ($t.GetField('amount',$flags).GetValue($obj) -ne 0x10022aa -or $t.GetField('queue',$flags).GetValue($obj) -ne 'paint') {throw 'Encoded paint command'}
$t.GetField('queue',$flags).SetValue($obj,$null)
Invoke-PanelClick 'PaintBack'
if($ui.FindName('PaintPage').Visibility -ne 'Collapsed') {throw 'Paint navigation'}
'Color selection, preview, HEX validation, guest permissions and application passed'
Test-PanelButtons 't|ready|2-23|85|50|100|100|Lada_C|1|0|88|host|1|0|0|0|100:1:3:1' @('Fuel') @('Overhaul','Fluids','Finish')
Test-PanelButtons 't|ready|2-23|85|50|100|100|Lada_C|1|0|88|host|1|0|0|0|100:1:3:1:39:12:80' @('Overhaul','Fluids','Finish','Fuel','UndoBoxes') @('Bring','Spares')
if (!$ui.FindName('CarHint').Text.Contains('39%')) {throw 'Missing fluid level'}
Test-PanelButtons 't|ready|2-23|85|50|100|100|Lada_C|1|0|88|guest|0|0|0|0|100:1:3:1:39:12:80' @() @('Overhaul','Fluids','Finish')
Test-PanelButtons 't|overhaul:42:1:1:1:1:4:0:0|2-23|85|50|100|100|Lada_C|1|0|88|guest|0|1|0|0|100:4:0:0:100:100:100' @('Overhaul','Fluids','Finish') @('Bring')
if (!$ui.FindName('Feedback').Text.Contains('42')) {throw 'Missing service result'}
Test-PanelButtons 't|ready|2-23|85|50|100|100|-|0|0|0|solo|0|0|0|0|-:-:-:0:-:-:-' @('SpawnToggle') @('Spawn')
Test-PanelButtons 't|ready|2-25|85|50|100|100|-|0|0|0|solo|0|0|0|0|-:-:-:0:-:-:-' @('Spawn','Boxes') @('Bring')
$t.GetMethod('ToggleSpawn',$flags).Invoke($obj,@())
$models=$ui.FindName('ModelButtons').Children
if($models.Count -ne 30 -or $ui.FindName('SpawnPage').Visibility -ne 'Visible') {throw 'Vehicle list not shown'}
if(($models | Where-Object Tag -eq 22) -or ($models.Tag | Sort-Object -Unique).Count -ne 30) {throw 'Invalid vehicle IDs'}
$model=$models | Where-Object Tag -eq 23
$model.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
if (!$ui.FindName('Spawn').Content.Contains('Kaiju')) {throw 'Wrong selected model'}
Test-PanelButtons 't|ready|2-25|85|50|100|100|Lada_C|1|0|88|host|1|0|0|0|100:1:3:0:39:12:80' @('Fuel') @('Spawn')
Test-PanelButtons 't|ready|2-25|85|50|100|100|-|0|0|0|guest|0|0|0|0|-:-:-:0:-:-:-' @() @('Spawn')
Test-PanelButtons 't|created:23|2-25|85|50|100|100|-|0|0|0|guest|0|1|0|0|-:-:-:0:-:-:-' @('Spawn') @('Bring')
if (!$ui.FindName('Feedback').Text.Contains('Kaiju')) {throw 'Missing spawn confirmation'}
$t.GetMethod('ToggleMap',$flags).Invoke($obj,@())
if($ui.FindName('SpawnPage').Visibility -ne 'Collapsed' -or $ui.FindName('MapPage').Visibility -ne 'Visible'){throw 'Spawn and map page conflict'}
'Vehicle catalogue, model selection, permissions and map switching passed'
$base='t|ready|22-123-456|90|75|100|100|Lada_C|1|0|88|solo|0|0|0|0|100:4:0|'
$origin='N,123,0,0,0'
$target='V,55,GolfCar_C,877,50000,5000'
$road='R,1,1,0,0,50000,0,50000,40000,50000,-40000'
function Update-TestMap([string]$sample){
    Test-PanelButtons ($base+$sample) @('All') @('Friend')
}
Update-TestMap "$origin;$target;$road"
$list=$ui.FindName('Destinations').Children
if($list.Count -ne 1) {throw 'Expected one destination'}
$click=[Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent)
$list[0].RaiseEvent($click)
function Get-TestRoute {
    $t.GetMethod('RouteTo',$flags).Invoke($obj,@([Windows.Point]::new(500,50)))
}
$route=Get-TestRoute
# Integrating (500t,400t(1-t)) to the nearest exit and adding the final leg gives 559.52 m.
if(!$route.Road -or $route.Path.Count -lt 20 -or [Math]::Abs($route.Length-559.52) -gt 1 -or $route.Angle -le 0){throw 'Road geometry or right bearing is wrong'}
if(!$ui.FindName('StopRoute').IsEnabled -or !$ui.FindName('RouteTitle').Text.Contains('Golf')){throw 'Destination not selected'}
Update-TestMap "$origin;$road"
if($list.Count -ne 1 -or $t.GetField('destination',$flags).GetValue($obj).Live){throw 'Unloaded vehicle not marked as last known'}
Update-TestMap "N,123,49700,5000,180;$target;$road"
if(!(Get-TestRoute).Arrived){throw 'Failed to detect arrival'}
Update-TestMap "N,123,49700,5000,180;X,55,GolfCar_C,877,50000,5000;$road"
if($list.Count -or $ui.FindName('StopRoute').IsEnabled){throw 'Occupied vehicle still targeted'}
Update-TestMap "N,222,0,0,90;$target"
if((Get-TestRoute).Road -or (Get-TestRoute).Angle -ge 0){throw 'Road cache leaked between worlds or left bearing wrong'}
Update-TestMap "N,222,0,0,90;$target;R,0,1,0,0,10000,0,10000,0,10000,0;R,5,1,40000,0,50000,0,10000,0,10000,0"
if((Get-TestRoute).Road){throw 'Route crossed a gap in the road'}
Update-TestMap 'N,223,0,0,0'
if($list.Count){throw 'Stale vehicle in new world'}
'Navigation, road geometry, arrival, bearings and map cache passed'

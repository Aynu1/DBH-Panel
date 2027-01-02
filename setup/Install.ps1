param([string]$GameDir, [switch]$NoShortcut, [switch]$InteractiveInstall)
$ErrorActionPreference='Stop'
trap {
    if (!$InteractiveInstall) { break }
    Write-Host $_.Exception.Message -ForegroundColor Red
    Read-Host 'Установка остановлена. Для выхода нажмите Enter' | Out-Null
    exit 1
}
function Find-DBHGame {
    $steam=(Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (!$steam) { $steam=Join-Path $env:ProgramFiles 'Steam' }
    $libraries=@($steam)
    $vdf=Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        foreach ($line in (Get-Content -LiteralPath $vdf -Encoding UTF8)) {
            if ($line -match '^\s*"path"\s+"(.+)"') { $libraries+=$Matches[1].Replace('\\','\') }
        }
    }
    foreach ($lib in $libraries) {
        $folder=Join-Path $lib 'steamapps\common\Drive Beyond Horizons'
        if (Test-Path -LiteralPath "$folder\DriveBeyondHorizons\Binaries\Win64\DriveBeyondHorizons-Win64-Shipping.exe") { return $folder }
    }
    Add-Type -AssemblyName System.Windows.Forms
    $dialog=New-Object Windows.Forms.FolderBrowserDialog
    $dialog.Description='Выберите папку Drive Beyond Horizons из библиотеки Steam'
    if ($dialog.ShowDialog() -eq 'OK') { return $dialog.SelectedPath }
    throw 'Папка игры не выбрана.'
}
if (!$GameDir) { $GameDir=Find-DBHGame }
$GameDir=(Resolve-Path -LiteralPath $GameDir).Path
$bin=Join-Path $GameDir 'DriveBeyondHorizons\Binaries\Win64'
$shipping=Join-Path $bin 'DriveBeyondHorizons-Win64-Shipping.exe'
if (!(Test-Path -LiteralPath $shipping -PathType Leaf)) { throw "Не найдена игра в $GameDir" }
$dest=Join-Path $env:LOCALAPPDATA 'RoadsideDBH'
$panel=Join-Path $dest 'Roadside.exe'
$samePanel=(Test-Path -LiteralPath $panel) -and ((Get-FileHash -LiteralPath $panel).Hash -eq (Get-FileHash -LiteralPath "$PSScriptRoot\Roadside.exe").Hash)
foreach ($p in (Get-Process DriveBeyondHorizons-Win64-Shipping,Roadside -ErrorAction SilentlyContinue)) {
    if (!$p.Path -or $p.Path -eq $shipping -or ($p.Path -eq $panel -and !$samePanel)) { throw 'Перед установкой закройте игру и панель Roadside.' }
}
$bundle=Join-Path $PSScriptRoot 'UE4SS_v4.0.0.zip'
if ((Get-FileHash -LiteralPath $bundle).Hash -ne '251AD0D1381A241750E036F5918CBF2B5D7EC58EBC608CB2DD09D459D0C81E45') {
    throw 'Проверка архива UE4SS не пройдена.'
}
foreach ($name in 'Roadside.exe','main.lua') {
    if (!(Test-Path -LiteralPath (Join-Path $PSScriptRoot $name) -PathType Leaf)) { throw "Распакуйте архив полностью. Отсутствует $name" }
}
$ue=Join-Path $bin 'ue4ss'
$proxy=Join-Path $bin 'dwmapi.dll'
$fresh=!(Test-Path -LiteralPath $ue)
if ($fresh) {
    if ((Test-Path -LiteralPath $proxy) -or (Test-Path -LiteralPath "$proxy.roadside-disabled")) {
        throw 'Обнаружен другой загрузчик dwmapi.dll. Существующие файлы оставлены на месте.'
    }
} else {
    if (!(Test-Path -LiteralPath "$ue\UE4SS.dll") -or !(Test-Path -LiteralPath $proxy) -or
        (Get-FileHash -LiteralPath "$ue\UE4SS.dll").Hash -ne '3843D81A8280096B0DE3C750EEBF15507E374C250DC551CBF07E7BE7ACC1E2BA' -or
        (Get-FileHash -LiteralPath $proxy).Hash -ne '21FAFB3E49958E2B16721D57D5C1AF3EFCAAAE6D91A430BB6124A67E80F5FB42') {
        throw 'Уже установлен другой или отключённый загрузчик. Нужен активный UE4SS 4.0.0. Замены не выполнялись.'
    }
    if (!(Test-Path -LiteralPath "$ue\Mods\shared\UEHelpers\UEHelpers.lua")) { throw 'В установке UE4SS отсутствует UEHelpers.' }
    if ((Test-Path -LiteralPath "$ue\Mods\mods.txt") -and (Select-String -LiteralPath "$ue\Mods\mods.txt" -Pattern '^\s*Roadside\s*:\s*0')) {
        throw 'Roadside выключен в Mods\mods.txt. Включите его и повторите установку.'
    }
}
$mod=Join-Path $ue 'Mods\Roadside'
$main=Join-Path $mod 'Scripts\main.lua'
if ((Test-Path -LiteralPath $main) -and !(Select-String -LiteralPath $main -SimpleMatch 'Roadside for Drive Beyond Horizons')) { throw 'Имя мода Roadside занято другим проектом.' }
Write-Host "Игра — $GameDir"
$backup=Join-Path $dest ('Backups\'+(Get-Date -Format yyyyMMdd-HHmmss-fff))
New-Item -ItemType Directory -Force -Path $backup,"$dest\ipc" | Out-Null
$saves=Join-Path $env:LOCALAPPDATA 'DriveBeyondHorizons\Saved\SaveGames'
if (Test-Path -LiteralPath $saves) {
    Get-ChildItem -LiteralPath $saves -Filter '*.sav' -File | Where-Object Name -ne 'SteamTicket.sav' | Copy-Item -Destination $backup
}
if (Test-Path -LiteralPath $main) { Copy-Item -LiteralPath $main -Destination $backup }
if (Test-Path -LiteralPath $panel) { Copy-Item -LiteralPath $panel -Destination $backup }
if ($fresh) {
    $stage=Join-Path $dest ('Loader-'+[guid]::NewGuid().ToString('N'))
    Expand-Archive -LiteralPath $bundle -DestinationPath $stage
    Set-Content -LiteralPath "$stage\ue4ss\Mods\mods.txt" -Value 'Roadside : 1' -Encoding ASCII
    Copy-Item -LiteralPath "$stage\ue4ss" -Destination $bin -Recurse
}
New-Item -ItemType Directory -Force -Path "$mod\Scripts" | Out-Null
Copy-Item -LiteralPath "$PSScriptRoot\main.lua" -Destination $main -Force
if (!(Test-Path -LiteralPath "$ue\Mods\mods.txt") -or !(Select-String -LiteralPath "$ue\Mods\mods.txt" -Pattern '^\s*Roadside\s*:\s*1')) {
    if (!(Test-Path -LiteralPath "$mod\enabled.txt")) { New-Item -ItemType File -Path "$mod\enabled.txt" | Out-Null }
}
if (!$samePanel) { Copy-Item -LiteralPath "$PSScriptRoot\Roadside.exe" -Destination $panel -Force }
if ($fresh) { [IO.File]::Copy("$stage\dwmapi.dll",$proxy,$false) }
if (!$NoShortcut) {
    $shell=New-Object -ComObject WScript.Shell
    $link=Join-Path ([Environment]::GetFolderPath('Desktop')) 'Roadside — Drive Beyond Horizons.lnk'
    $shortcut=$shell.CreateShortcut($link)
    $shortcut.TargetPath=$panel
    $shortcut.WorkingDirectory=$dest
    $shortcut.Description='Roadside 2.7 • F8 — свернуть и вернуть панель'
    $shortcut.Save()
}
Set-Content -LiteralPath "$dest\game.txt" -Value $bin -Encoding UTF8
if (Test-Path -LiteralPath "$dest\autostart.off") {
    Write-Host "Готово. Автозапуск выключен. Откройте Roadside с рабочего стола." -ForegroundColor Green
} else {
    Write-Host "Готово. Запустите игру и нажмите F8, чтобы открыть панель." -ForegroundColor Green
}
Write-Host "Панель — $panel"
Write-Host "Резервная копия — $backup"

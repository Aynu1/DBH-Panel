$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
New-Item -ItemType Directory -Force -Path 'dev' | Out-Null
if (!(Test-Path -LiteralPath 'dev\ue4ss.zip')) {
    $ProgressPreference='SilentlyContinue'
    $url='https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/UE4SS_v4.0.0.zip'
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile 'dev\ue4ss.zip'
}
& "$PSScriptRoot\Build.ps1" -Output 'dev\Roadside.exe'
$release=Join-Path $PSScriptRoot 'dist'
$stage=Join-Path $PSScriptRoot 'dev\package'
New-Item -ItemType Directory -Force -Path $release,$stage | Out-Null
if ((Get-FileHash 'dev\ue4ss.zip').Hash -ne '251AD0D1381A241750E036F5918CBF2B5D7EC58EBC608CB2DD09D459D0C81E45') { throw 'Unexpected UE4SS archive' }
Copy-Item 'dev\ue4ss.zip' "$stage\UE4SS_v4.0.0.zip" -Force
Copy-Item 'dev\Roadside.exe','Roadside\Scripts\main.lua' -Destination $stage -Force
foreach ($file in 'Install.ps1','README.txt') {
    $data=(Get-Content -LiteralPath "setup\$file" -Encoding UTF8) -join "`r`n"
    Set-Content -LiteralPath "$stage\$file" -Value $data -Encoding UTF8
}
Get-Content 'setup\Install.cmd' | Set-Content "$stage\Install.cmd" -Encoding Ascii
$files='Roadside.exe','main.lua','Install.cmd','Install.ps1','README.txt','UE4SS_v4.0.0.zip' | ForEach-Object {Join-Path $stage $_}
Compress-Archive -LiteralPath $files -DestinationPath "$release\Roadside-Coop.zip" -Force
Get-FileHash "$release\Roadside-Coop.zip"

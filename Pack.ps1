$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
& "$PSScriptRoot\Build.ps1" -Output 'dev\Roadside.exe'
$release=Join-Path $PSScriptRoot 'dist'
$stage=Join-Path $PSScriptRoot 'dev\package'
New-Item -ItemType Directory -Force -Path $release,$stage | Out-Null
Copy-Item 'dev\Roadside.exe' -Destination $release -Force
Copy-Item 'dev\Roadside.exe' -Destination $stage -Force
Get-Content 'setup\README.txt' -Encoding UTF8 | Set-Content "$stage\README.txt" -Encoding UTF8
Get-Content 'setup\Install.cmd' | Set-Content "$stage\Install.cmd" -Encoding Ascii
$files='Roadside.exe','Install.cmd','README.txt' | ForEach-Object {Join-Path $stage $_}
Compress-Archive -LiteralPath $files -DestinationPath "$release\Roadside-Coop.zip" -Force
Get-FileHash "$release\Roadside-Coop.zip","$release\Roadside.exe"

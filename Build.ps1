param([string]$Output = 'Roadside.exe')
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
New-Item -ItemType Directory -Force -Path 'dev' | Out-Null
if (!(Test-Path -LiteralPath 'dev\ue4ss.zip')) {
    $ProgressPreference='SilentlyContinue'
    $url='https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/UE4SS_v4.0.0.zip'
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile 'dev\ue4ss.zip'
}
if ((Get-FileHash 'dev\ue4ss.zip').Hash -ne '251AD0D1381A241750E036F5918CBF2B5D7EC58EBC608CB2DD09D459D0C81E45') { throw 'Unexpected UE4SS archive' }
# Windows PowerShell 5.1 needs an explicit UTF-8 BOM for localized messages.
[IO.File]::WriteAllText("$PSScriptRoot\dev\Install.ps1",(Get-Content 'setup\Install.ps1' -Encoding UTF8 -Raw),[Text.UTF8Encoding]::new($true))
$framework = "$env:windir\Microsoft.NET\Framework64\v4.0.30319"
& "$framework\csc.exe" /nologo /target:winexe /platform:x64 /codepage:65001 /optimize+ /out:$Output /resource:src\Panel.xaml,Panel.xaml /resource:dev\Install.ps1,Install.ps1 /resource:dev\ue4ss.zip,UE4SS_v4.0.0.zip /resource:Roadside\Scripts\main.lua,main.lua /reference:"$framework\WPF\PresentationFramework.dll" /reference:"$framework\WPF\PresentationCore.dll" /reference:"$framework\WPF\WindowsBase.dll" /reference:System.Xaml.dll src\Panel.cs src\Navigation.cs src\Setup.cs src\Paint.cs
if ($LASTEXITCODE -ne 0) { throw 'Build failed' }

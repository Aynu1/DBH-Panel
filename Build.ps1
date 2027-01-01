param([string]$Output = 'Roadside.exe')
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$framework = "$env:windir\Microsoft.NET\Framework64\v4.0.30319"
& "$framework\csc.exe" /nologo /target:winexe /platform:x64 /codepage:65001 /optimize+ /out:$Output /resource:src\Panel.xaml,Panel.xaml /reference:"$framework\WPF\PresentationFramework.dll" /reference:"$framework\WPF\PresentationCore.dll" /reference:"$framework\WPF\WindowsBase.dll" /reference:System.Xaml.dll src\Panel.cs src\Navigation.cs
if ($LASTEXITCODE -ne 0) { throw 'Build failed' }

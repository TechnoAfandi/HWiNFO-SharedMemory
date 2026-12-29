# Builds dist\HWiNFO-SharedMemory.exe with the C# compiler included in Windows. Nothing to install.
# Exit the running app first (right-click its tray icon).
$ErrorActionPreference = 'Stop'
$net = "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319"
$src = Join-Path $PSScriptRoot 'src'
$out = Join-Path $PSScriptRoot 'dist\HWiNFO-SharedMemory.exe'
New-Item -ItemType Directory -Force (Split-Path $out) | Out-Null
& "$net\csc.exe" /nologo /target:winexe /optimize+ /platform:x64 "/out:$out" `
    "/win32manifest:$src\app.manifest" "/win32icon:$src\app.ico" `
    "/resource:$src\MainWindow.xaml,MainWindow.xaml" "/resource:$src\HWiNFO-SharedMemory.ps1,HWiNFO-SharedMemory.ps1" `
    "/lib:$net,$net\WPF" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Xml.dll `
    /r:Microsoft.CSharp.dll /r:System.Xaml.dll /r:WindowsBase.dll /r:PresentationCore.dll /r:PresentationFramework.dll `
    "$src\Program.cs"
if ($LASTEXITCODE) { throw 'Build failed.' }
Write-Host "Built $out"

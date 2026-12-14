$ErrorActionPreference='Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
$dir='dist\Orbit-0.8.0\Orbit-Windows-x64'
$release='build\windows\x64\runner\Release'
New-Item -ItemType Directory -Path $dir -Force|Out-Null
foreach($file in 'orbit.exe','flutter_windows.dll','sqlite3_flutter_libs_plugin.dll','sqlite3.dll','data'){
 Copy-Item -LiteralPath (Join-Path $release $file) -Destination $dir -Recurse -Force
}
Copy-Item -LiteralPath 'tool\install.ps1' -Destination $dir
Compress-Archive -Path $dir -DestinationPath 'dist\Orbit-0.8.0\Orbit-Windows-x64.zip' -Force
Get-FileHash 'dist\Orbit-0.8.0\Orbit-Windows-x64.zip'

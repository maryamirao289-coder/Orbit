# Optional per-user install. No administrator privileges required.
$ErrorActionPreference='Stop'
$dest=Join-Path $env:LOCALAPPDATA 'Programs\Orbit'
if(Test-Path $dest){throw 'Target exists. Close Orbit and move the old program directory aside before installing.'}
New-Item -ItemType Directory -Path $dest |Out-Null
foreach($file in 'orbit.exe','flutter_windows.dll','sqlite3_flutter_libs_plugin.dll','sqlite3.dll','data'){
 Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $dest -Recurse
}
$menu=[Environment]::GetFolderPath('Programs')
$path=Join-Path $menu 'Orbit.lnk'
if(!(Test-Path $path)){
 $shortcut=(New-Object -ComObject WScript.Shell).CreateShortcut($path)
 $shortcut.TargetPath=Join-Path $dest 'orbit.exe'
 $shortcut.WorkingDirectory=$dest
 $shortcut.Save()
}
Write-Output $dest

# Run from project root after pub resolution on Windows without symlink privileges.
$ErrorActionPreference='Stop'
$dir='windows/flutter/ephemeral/.plugin_symlinks'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
foreach ($plugin in (Get-Content .flutter-plugins-dependencies -Raw | ConvertFrom-Json).plugins.windows) {
  $path = Join-Path $dir $plugin.name
  if (!(Test-Path -LiteralPath $path)) {
    New-Item -ItemType Junction -Path $path -Target (Resolve-Path $plugin.path).Path | Out-Null
  }
}

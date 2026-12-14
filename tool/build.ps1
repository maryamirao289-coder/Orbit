param([switch]$Windows,[switch]$Android,[switch]$Offline,[switch]$SkipTests)
$ErrorActionPreference='Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
$env:FLUTTER_SUPPRESS_ANALYTICS='true'
if(Test-Path 'D:\OrbitSDK\flutter\bin\flutter.bat'){
  $env:Path="D:\OrbitSDK\flutter\bin;$env:Path"
  $env:PUB_CACHE='D:\OrbitSDK\pub'
  $env:GRADLE_USER_HOME='D:\OrbitSDK\gradle'
  if(!$env:FLUTTER_STORAGE_BASE_URL){$env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'}
  if(Test-Path 'D:\OrbitSDK\android-sdk\platforms\android-36\android.jar'){
    $env:ANDROID_HOME='D:\OrbitSDK\android-sdk'
    $env:ANDROID_SDK_ROOT=$env:ANDROID_HOME
  }
}
if(!$env:JAVA_HOME -and (Test-Path 'D:\Software\ANDROID APK\jbr\bin\java.exe')){$env:JAVA_HOME='D:\Software\ANDROID APK\jbr'}
if($env:JAVA_HOME){$env:Path="$env:JAVA_HOME\bin;$env:Path"}
function Invoke-OrbitCheck([string]$Label){
 if($LASTEXITCODE -ne 0){throw "$Label failed ($LASTEXITCODE)"}
}
if($Offline){flutter pub get --offline}else{flutter pub get}
if(Test-Path .flutter-plugins-dependencies){
  & "$PSScriptRoot\links.ps1"
  flutter pub get --offline
}
Invoke-OrbitCheck 'pub get'
if(!$SkipTests){
 dart format --output=none --set-exit-if-changed lib test tool
 Invoke-OrbitCheck 'format'
 flutter analyze --no-pub
 Invoke-OrbitCheck 'analyze'
 flutter test --no-pub -r expanded
 Invoke-OrbitCheck 'test'
}
if($Windows){
 flutter build windows --no-pub
 Invoke-OrbitCheck 'Windows'
 & "$PSScriptRoot\package.ps1"
}
if($Android){
 flutter build apk --debug --no-pub
 Invoke-OrbitCheck 'APK'
 New-Item -ItemType Directory -Path 'dist\Orbit-0.8.0' -Force|Out-Null
 Copy-Item -LiteralPath 'build\app\outputs\flutter-apk\app-debug.apk' -Destination 'dist\Orbit-0.8.0\Orbit-Android-debug.apk'
}

# Builds build\HangoutMansion.apk, ready to sideload onto the Quest 3.
Set-Location $PSScriptRoot
$godot = Join-Path $PSScriptRoot "tools\Godot_v4.7.2-stable_win64_console.exe"
New-Item -ItemType Directory -Force build | Out-Null
# Without this Gradle leaves a daemon running that keeps Godot from exiting.
# The template's 4.5 GB Gradle heap ran out compressing the hot tub guest models; give it 8 GB.
$env:GRADLE_OPTS = "-Dorg.gradle.daemon=false -Dorg.gradle.jvmargs=-Xmx8g"
function Export-Mansion {
    # Run through cmd so Godot's warnings on stderr are not treated as PowerShell errors.
    cmd /c "`"$godot`" --headless --path . --install-android-build-template --export-debug `"Quest 3`" build/HangoutMansion.apk 2>&1"
}
# The camera plugin for real drinks (real_drinks.gd; built by build_detect.ps1, which needs the
# Android build template that an export installs: on a fresh checkout, export once first).
if (-not (Test-Path "android\build\gradlew.bat")) { Export-Mansion }
try {
    & (Join-Path $PSScriptRoot "build_detect.ps1") -PluginOnly
} catch {
    Write-Host "The camera plugin didn't build: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
$env:GRADLE_OPTS = "-Dorg.gradle.daemon=false -Dorg.gradle.jvmargs=-Xmx8g"
Export-Mansion
Get-Item build\HangoutMansion.apk | Select-Object Name, Length, LastWriteTime

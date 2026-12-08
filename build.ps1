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
# The camera plugin for real drinks (src/drinks/real_drinks.gd; built by build_detect.ps1, which
# needs the Android build template that an export installs: on a fresh checkout, export once first).
if (-not (Test-Path "android\build\gradlew.bat")) { Export-Mansion }
try {
    & (Join-Path $PSScriptRoot "build_detect.ps1") -PluginOnly
} catch {
    Write-Host "The camera plugin didn't build: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
$env:GRADLE_OPTS = "-Dorg.gradle.daemon=false -Dorg.gradle.jvmargs=-Xmx8g"

# local.env DYNAMIC_RESOLUTION=off: build without Meta's dynamic resolution (the Meta plugin's
# project setting, on by default; it's read when the app starts, so it can't be switched in the
# game). project.godot gets the setting for the export only and is put back byte for byte after.
$dynresOff = $false
if (Test-Path local.env) {
    $line = Get-Content local.env | Where-Object { $_ -match '^\s*DYNAMIC_RESOLUTION\s*=' } | Select-Object -Last 1
    if ($line) { $dynresOff = ($line -replace '^[^=]*=\s*', '' -replace '\s+#.*$', '').Trim().Trim('"', "'") -match '^(off|false|0|no)$' }
}
$project = Join-Path $PSScriptRoot "project.godot"
$original = $null
if ($dynresOff) {
    $original = [IO.File]::ReadAllBytes($project)
    $text = [Text.Encoding]::UTF8.GetString($original)
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $text = $text -replace '(?m)^openxr/extensions/meta/dynamic_resolution=.*\r?\n', ''
    $text = $text -replace "(?m)^(\[xr\]\r?\n)", "`$1${nl}openxr/extensions/meta/dynamic_resolution=false$nl"
    [IO.File]::WriteAllText($project, $text, (New-Object Text.UTF8Encoding $false))
    Write-Host "local.env: building with Meta dynamic resolution OFF" -ForegroundColor Yellow
}
try {
    Export-Mansion
} finally {
    if ($original) { [IO.File]::WriteAllBytes($project, $original) }
}
Get-Item build\HangoutMansion.apk | Select-Object Name, Length, LastWriteTime

# Builds the Detect Test APK (build\DetectTest.apk, package com.homebrew.hangoutmansion.detecttest)
# and optionally installs and launches it. It installs next to the mansion. The camera plugin it
# builds (addons\cam_detect\bin\CamDetect.aar) also goes into the mansion's own build, for real
# drinks: build.ps1 runs this with -PluginOnly. See docs/DETECT_TEST.md.
#
# Usage:  .\build_detect.ps1                 download the model (once), build the plugin and the APK
#         .\build_detect.ps1 -Deploy         ...then install + launch on the Quest (USB or Wi-Fi)
#         .\build_detect.ps1 -Deploy -Log    ...and stream the test's log (Ctrl+C to stop)
#         .\build_detect.ps1 -SkipPlugin     reuse addons\cam_detect\bin\CamDetect.aar
#         .\build_detect.ps1 -DeployOnly -Log  install the last build without rebuilding
#         .\build_detect.ps1 -PluginOnly     only the models and the plugin, and only if its
#                                            sources (or the trained model) changed since
param([switch]$Deploy, [switch]$Log, [switch]$SkipPlugin, [switch]$SkipCheck, [switch]$DeployOnly, [switch]$PluginOnly)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$root = $PSScriptRoot
$godot = Join-Path $root "tools\Godot_v4.7.2-stable_win64_console.exe"
$pluginDir = Join-Path $root "detect_test\android_plugin"
$assets = Join-Path $pluginDir "src\main\assets"
$model = Join-Path $assets "efficientdet_lite0.tflite"
$aarOut = Join-Path $root "addons\cam_detect\bin\CamDetect.aar"
$apk = "build\DetectTest.apk"
$package = "com.homebrew.hangoutmansion.detecttest"

# The Java and Android SDKs: the environment, else Godot's own Android export settings.
function Get-GodotSetting([string]$key) {
    $f = Get-ChildItem "$env:APPDATA\Godot\editor_settings-4*.tres" -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
    if (-not $f) { return $null }
    $m = Select-String -Path $f.FullName -Pattern ("^" + [regex]::Escape($key) + '\s*=\s*"(.*)"') | Select-Object -First 1
    if ($m) { return $m.Matches[0].Groups[1].Value.Replace('/', '\') }
    return $null
}
if (-not $env:JAVA_HOME) {
    $env:JAVA_HOME = Get-GodotSetting "export/android/java_sdk_path"
    if (-not $env:JAVA_HOME) { $env:JAVA_HOME = "C:\Program Files\Microsoft\jdk-17.0.20.8-hotspot" }
}
$sdk = $env:ANDROID_HOME
if (-not $sdk) { $sdk = Get-GodotSetting "export/android/android_sdk_path" }
if (-not $sdk) { $sdk = Join-Path $env:USERPROFILE "Development\AndroidSDK" }
$env:ANDROID_HOME = $sdk
$env:ANDROID_SDK_ROOT = $sdk
$adb = (Get-Command adb -ErrorAction SilentlyContinue).Source
if (-not $adb) { $adb = Join-Path $sdk "platform-tools\adb.exe" }

if (-not $DeployOnly) {
    # 1. The models, downloaded once: the detector (MediaPipe EfficientDet-Lite0, int8, about
    #    4 MB, for the CPU; float16, about 7 MB, for the GPU) and the image embedder for taught
    #    objects (MobileNetV3 small, about 4 MB).
    $models = @(
        @{ File = $model; Urls = @(
            "https://huggingface.co/litert-community/MediaPipe-ObjectDetector-EfficientDet-Lite0/resolve/main/efficientdet_lite0_int8.tflite",
            "https://storage.googleapis.com/mediapipe-models/object_detector/efficientdet_lite0/int8/latest/efficientdet_lite0.tflite") },
        @{ File = (Join-Path $assets "efficientdet_lite0_f16.tflite"); Urls = @(
            "https://storage.googleapis.com/mediapipe-models/object_detector/efficientdet_lite0/float16/latest/efficientdet_lite0.tflite") },
        @{ File = (Join-Path $assets "mobilenet_v3_small.tflite"); Urls = @(
            "https://storage.googleapis.com/mediapipe-models/image_embedder/mobilenet_v3_small/float32/latest/mobilenet_v3_small.tflite") }
    )
    New-Item -ItemType Directory -Force $assets | Out-Null
    foreach ($m in $models) {
        if (Test-Path $m.File) { continue }
        foreach ($u in $m.Urls) {
            try {
                Write-Host "Downloading $(Split-Path $m.File -Leaf) from $u ..."
                Invoke-WebRequest -Uri $u -OutFile $m.File -UseBasicParsing
                if ((Get-Item $m.File).Length -gt 1000000) { break }
                Remove-Item $m.File
            } catch {
                Write-Host "  failed: $($_.Exception.Message)" -ForegroundColor Yellow
                if (Test-Path $m.File) { Remove-Item $m.File }
            }
        }
        if (-not (Test-Path $m.File)) { throw "Couldn't download $(Split-Path $m.File -Leaf). Put it in $assets by hand." }
    }

    # 1b. The hand classifier trained on the PC (detect_test\training\, from the notebook), if
    #     any: copied into the plugin's assets, or taken out of them when it's been deleted.
    #     Either change needs the plugin rebuilt, so it is even with -SkipPlugin.
    $trainDir = Join-Path $root "detect_test\training"
    $modelChanged = $false
    foreach ($name in @("hand_classifier.tflite", "hand_classifier_labels.txt")) {
        $from = Join-Path $trainDir $name
        $to = Join-Path $assets $name
        if (Test-Path $from) {
            if (-not (Test-Path $to) -or (Get-FileHash $from).Hash -ne (Get-FileHash $to).Hash) {
                Copy-Item $from $to -Force
                $modelChanged = $true
            }
        } elseif (Test-Path $to) {
            Remove-Item $to
            $modelChanged = $true
        }
    }
    $hasModel = Test-Path (Join-Path $assets "hand_classifier.tflite")
    if ($hasModel -ne (Test-Path (Join-Path $assets "hand_classifier_labels.txt"))) {
        throw "detect_test\training\ needs both hand_classifier.tflite and hand_classifier_labels.txt (the notebook downloads both)."
    }
    if ($modelChanged) {
        Write-Host ("Trained hand classifier: " + $(if ($hasModel) { "updated in the app" } else { "removed from the app" })) -ForegroundColor Cyan
        if ($SkipPlugin) { Write-Host "  (rebuilding the plugin for it despite -SkipPlugin)"; $SkipPlugin = $false }
    }

    # 2. The Android plugin (CamDetect.aar), built with the Godot build template's Gradle wrapper.
    #    With -PluginOnly (from build.ps1) it's skipped when the .aar is newer than every source.
    if ($PluginOnly -and (Test-Path $aarOut)) {
        $aarTime = (Get-Item $aarOut).LastWriteTime
        $newer = Get-ChildItem $pluginDir -Recurse -File | Where-Object {
            $_.FullName -notmatch '\\(build|\.gradle)\\' -and $_.LastWriteTime -gt $aarTime } | Select-Object -First 1
        if (-not $newer) {
            Write-Host "Camera plugin is up to date: $aarOut" -ForegroundColor Green
            $SkipPlugin = $true
        } else {
            Write-Host "Camera plugin: $($newer.Name) changed, rebuilding it"
        }
    }
    if (-not $SkipPlugin) {
        $gradlew = Join-Path $root "android\build\gradlew.bat"
        if (-not (Test-Path $gradlew)) { throw "android\build is missing: run .\build.ps1 once first (it installs Godot's Android build template)." }
        Write-Host "Building the CamDetect plugin (JAVA_HOME=$env:JAVA_HOME, ANDROID_HOME=$sdk) ..."
        $ErrorActionPreference = "Continue"
        cmd /c "`"$gradlew`" -p `"$pluginDir`" assembleRelease --no-daemon 2>&1"
        $code = $LASTEXITCODE
        $ErrorActionPreference = "Stop"
        if ($code -ne 0) { throw "The plugin build failed (see above)." }
        $built = Get-ChildItem (Join-Path $pluginDir "build\outputs\aar\*.aar") | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if (-not $built) { throw "No .aar came out of the plugin build." }
        New-Item -ItemType Directory -Force (Split-Path $aarOut) | Out-Null
        Copy-Item $built.FullName $aarOut -Force
        Write-Host "Plugin: $aarOut" -ForegroundColor Green
    } elseif (-not (Test-Path $aarOut)) {
        throw "$aarOut is missing; run without -SkipPlugin."
    }
    if ($PluginOnly) { exit 0 }

    # 3. Parse-check the test's scripts (a broken script would only show up in the headset).
    if (-not $SkipCheck) {
        $ErrorActionPreference = "Continue"
        foreach ($s in @("res://src/drinks/drink_shapes.gd", "res://src/drinks/drink_tracker.gd", "res://detect_test/dt_panel.gd", "res://detect_test/detect_test.gd")) {
            $out = cmd /c "`"$godot`" --headless --xr-mode off --path . --check-only -s $s 2>&1" | Out-String
            if ($LASTEXITCODE -ne 0 -or $out -match "Parse Error|SCRIPT ERROR") {
                Write-Host $out
                throw "Script check failed: $s"
            }
        }
        $ErrorActionPreference = "Stop"
        Write-Host "Scripts parse OK." -ForegroundColor Green
    }

    # 4. The APK, from the "Quest 3 Detect Test" export preset.
    New-Item -ItemType Directory -Force build | Out-Null
    $env:GRADLE_OPTS = "-Dorg.gradle.daemon=false"
    $ErrorActionPreference = "Continue"
    cmd /c "`"$godot`" --headless --path . --install-android-build-template --export-debug `"Quest 3 Detect Test`" $apk 2>&1"
    $ErrorActionPreference = "Stop"
    if (-not (Test-Path $apk)) { throw "Export failed: no $apk." }
    Get-Item $apk | Select-Object Name, Length, LastWriteTime
}

if (-not ($Deploy -or $DeployOnly)) { exit 0 }

# 5. Install and launch (USB if plugged in, otherwise Wi-Fi via quest-ip.txt; see deploy.ps1).
$ErrorActionPreference = "Continue"
& $adb start-server | Out-Null
function Get-ReadyDevices { & $adb devices | Select-Object -Skip 1 | Where-Object { $_ -match "\tdevice$" } | ForEach-Object { $_.Split("`t")[0] } }
$devices = @(Get-ReadyDevices)
$serial = $devices | Where-Object { $_ -notmatch ":" } | Select-Object -First 1
if (-not $serial -and (Test-Path "quest-ip.txt")) {
    $ip = (Get-Content "quest-ip.txt" -Raw).Trim()
    & $adb connect "${ip}:5555" | Out-Null
    $serial = Get-ReadyDevices | Where-Object { $_ -eq "${ip}:5555" } | Select-Object -First 1
}
if (-not $serial) { $serial = $devices | Select-Object -First 1 }
if (-not $serial) {
    Write-Host "No headset found. Plug it in (or run .\deploy.ps1 -Wifi once), wake it, and retry with -DeployOnly." -ForegroundColor Yellow
    exit 1
}
Write-Host "Headset: $serial"
& $adb -s $serial install -r -g $apk
if ($LASTEXITCODE -ne 0) {
    Write-Host "Install failed; removing the old copy and retrying..." -ForegroundColor Yellow
    & $adb -s $serial uninstall $package | Out-Null
    & $adb -s $serial install -g $apk
    if ($LASTEXITCODE -ne 0) { throw "adb install failed." }
}
& $adb -s $serial shell am force-stop $package
& $adb -s $serial shell am start -n "$package/com.godot.game.GodotAppLauncher" | Out-Null
Write-Host "Started Detect Test. Put the headset on." -ForegroundColor Green
if ($Log) {
    & $adb -s $serial logcat -c
    # Godot's prints (DT: ...) and the plugin's own lines.
    & $adb -s $serial logcat -s godot:I CamDetect:I
}

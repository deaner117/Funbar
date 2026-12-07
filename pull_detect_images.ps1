# Moves the Detect Test's teach photos from the Quest to this PC, for training a hand classifier
# (see "Training a model on the laptop" in docs/DETECT_TEST.md):
#  1. copies the headset's train/<label>/*.jpg into detect_test\training\images\<label>\
#     (adding to what earlier pulls brought; nothing on the PC is replaced),
#  2. deletes them from the headset once every one has arrived (-Keep leaves them there),
#  3. zips detect_test\training\images into detect_test\training\images.zip for the notebook.
#
# Usage:  .\pull_detect_images.ps1          pull, delete from the headset, zip
#         .\pull_detect_images.ps1 -Keep    pull and zip, leave them on the headset
#         .\pull_detect_images.ps1 -ZipOnly just zip what's on the PC (after deleting bad photos)
param([switch]$Keep, [switch]$ZipOnly)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$package = "com.homebrew.hangoutmansion.detecttest"
$remote = "/sdcard/Android/data/$package/files/train"
$training = Join-Path $PSScriptRoot "detect_test\training"
$images = Join-Path $training "images"
$zip = Join-Path $training "images.zip"
New-Item -ItemType Directory -Force $images | Out-Null

function Show-Counts {
    $total = 0
    Get-ChildItem $images -Directory | Sort-Object Name | ForEach-Object {
        $n = @(Get-ChildItem $_.FullName -Filter *.jpg).Count
        $total += $n
        Write-Host ("  {0,-8} {1,5} photos" -f $_.Name, $n)
    }
    Write-Host ("  {0,-8} {1,5}" -f "total", $total)
}

if (-not $ZipOnly) {
    # The headset: USB if plugged in, otherwise Wi-Fi via quest-ip.txt (as deploy.ps1).
    $adb = (Get-Command adb -ErrorAction SilentlyContinue).Source
    if (-not $adb) {
        $sdk = $env:ANDROID_HOME
        if (-not $sdk) { $sdk = Join-Path $env:USERPROFILE "Development\AndroidSDK" }
        $adb = Join-Path $sdk "platform-tools\adb.exe"
    }
    $ErrorActionPreference = "Continue"
    & $adb start-server 2>&1 | Out-Null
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
        Write-Host "No headset found. Plug it in or wake it (and run .\deploy.ps1 -Wifi once for Wi-Fi), then retry." -ForegroundColor Yellow
        exit 1
    }

    $list = @(& $adb -s $serial shell "find $remote -name '*.jpg' 2>/dev/null" | Where-Object { $_ -match "\.jpg\s*$" } | ForEach-Object { $_.Trim() })
    if ($list.Count -eq 0) {
        Write-Host "No photos on the headset (teach something first: every Teach press saves its snapshots)."
    } else {
        Write-Host "Pulling $($list.Count) photos from $serial ..."
        $tmp = Join-Path $env:TEMP ("detect_pull_" + [guid]::NewGuid().ToString("N"))
        New-Item -ItemType Directory -Force $tmp | Out-Null
        & $adb -s $serial pull $remote $tmp | Out-Null
        $pulled = @(Get-ChildItem $tmp -Recurse -Filter *.jpg)
        if ($pulled.Count -lt $list.Count) {
            Remove-Item -Recurse -Force $tmp
            throw "Only $($pulled.Count) of $($list.Count) photos arrived; nothing was deleted from the headset. Try again."
        }
        foreach ($f in $pulled) {
            $label = $f.Directory.Name
            $dest = Join-Path $images $label
            New-Item -ItemType Directory -Force $dest | Out-Null
            Move-Item $f.FullName (Join-Path $dest $f.Name) -Force
        }
        Remove-Item -Recurse -Force $tmp
        if ($Keep) {
            Write-Host "Left them on the headset (-Keep)."
        } else {
            & $adb -s $serial shell "rm -rf $remote"
            Write-Host "Deleted them from the headset."
        }
    }
    $ErrorActionPreference = "Stop"
}

Write-Host "Photos on this PC ($images):"
Show-Counts

# Windows' tar writes the zip with forward slashes (Compress-Archive in PowerShell 5.1 writes
# backslashes, which Linux, so Colab, unpacks as flat file names).
if (Test-Path $zip) { Remove-Item $zip }
& tar.exe -a -c -f $zip -C $training images
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $zip)) { throw "Zipping failed." }
$mb = [math]::Round((Get-Item $zip).Length / 1MB, 1)
Write-Host "Zipped for training: $zip ($mb MB). Upload it in the notebook (docs/DETECT_TEST.md)." -ForegroundColor Green

# Copies what you taught the Detect Test (the Teach buttons; its files/taught.bin) into the
# mansion, so real drinks there know your cans, cups and glasses too. The mansion has no Teach
# buttons of its own. Both apps must be installed as debug builds (build.ps1 and
# build_detect.ps1 make them so), with the headset connected (USB, or Wi-Fi via deploy.ps1 -Wifi).
#
# Usage:  .\copy_taught.ps1          Detect Test -> mansion
#         .\copy_taught.ps1 -Back    mansion -> Detect Test
# A model trained on the laptop (docs/DETECT_TEST.md) needs none of this: it's built into both.
param([switch]$Back)

$test = "com.homebrew.hangoutmansion.detecttest"
$mansion = "com.homebrew.hangoutmansion"
$from = if ($Back) { $mansion } else { $test }
$to = if ($Back) { $test } else { $mansion }

$adb = (Get-Command adb -ErrorAction SilentlyContinue).Source
if (-not $adb) { $adb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe" }

$size = & $adb shell "run-as $from stat -c %s files/taught.bin 2>/dev/null"
if (-not $size -or [int]$size -le 0) {
    Write-Host "Nothing taught in $from yet (no files/taught.bin)." -ForegroundColor Yellow
    exit 1
}
# Both run-as in one pipe on the headset: each reads or writes only its own app's files.
& $adb shell "run-as $from cat files/taught.bin | run-as $to sh -c 'mkdir -p files && cat > files/taught.bin'"
$got = & $adb shell "run-as $to stat -c %s files/taught.bin 2>/dev/null"
if ("$got".Trim() -ne "$size".Trim()) {
    Write-Host "Copy failed ($size bytes in $from, '$got' in $to)." -ForegroundColor Red
    exit 1
}
& $adb shell am force-stop $to | Out-Null
Write-Host "Copied $size bytes of taught examples from $from to $to (restart it to load them)." -ForegroundColor Green

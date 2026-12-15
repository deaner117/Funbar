# Copies MP3s from a folder on this PC or the NAS onto the Quest's Music folder, over Wi-Fi or
# USB (adb; no need for the headset to show up in File Explorer). Keeps the folders below the one
# you give (Artist\Album\...), and skips songs already on the headset at the same size, so it
# can be run again after adding more. Restart the app afterwards to see the new songs.
#
#   .\push-music.ps1 "D:\Music"
#   .\push-music.ps1 "\\NAS\Music\Favourites"
#   .\push-music.ps1 "\\NAS\Music" -Into "NAS"      # under Music\NAS on the headset
param(
    [Parameter(Mandatory = $true)][string]$From,
    [string]$Into = ""
)
$ErrorActionPreference = "Stop"
$port = 5555
$ipFile = Join-Path $PSScriptRoot "quest-ip.txt"

if (-not (Test-Path -LiteralPath $From -PathType Container)) { Write-Error "Folder not found: $From"; exit 1 }
$root = (Resolve-Path -LiteralPath $From).ProviderPath.TrimEnd('\')

# adb writes notes (and its progress) to stderr, which Windows PowerShell would turn into a
# stopping error. A Godot import or export can stop adb's server; this starts it again.
$ErrorActionPreference = "Continue"
adb start-server 2>&1 | Out-Null
function Get-ReadyDevices { adb devices 2>$null | Select-String "\tdevice$" | ForEach-Object { ($_ -split "\t")[0] } }
$devices = @(Get-ReadyDevices)
$serial = $devices | Where-Object { $_ -notmatch ":" } | Select-Object -First 1
if (-not $serial) { $serial = $devices | Select-Object -First 1 }
if (-not $serial -and (Test-Path $ipFile)) {
    $ip = (Get-Content $ipFile -Raw).Trim()
    adb connect "${ip}:$port" 2>&1 | Out-Null
    $serial = @(Get-ReadyDevices) | Where-Object { $_ -eq "${ip}:$port" } | Select-Object -First 1
}
if (-not $serial) { Write-Error "No headset found. Run .\deploy.ps1 -Wifi once with it on USB, or plug it in."; exit 1 }

# The app needs "All files access" to open songs in Music (deploy.ps1 grants it too).
if (adb -s $serial shell pm path com.homebrew.hangoutmansion 2>$null) {
    adb -s $serial shell appops set --uid com.homebrew.hangoutmansion MANAGE_EXTERNAL_STORAGE allow 2>&1 | Out-Null
}

$dest = "/sdcard/Music"
if ($Into -ne "") { $dest = "$dest/$($Into.Trim('/'))" }

# What's there already: size and path of every MP3 under Music.
$have = @{}
adb -s $serial shell "find /sdcard/Music -type f -iname '*.mp3' -exec stat -c '%s|%n' {} + 2>/dev/null" | ForEach-Object {
    $i = $_.IndexOf("|")
    if ($i -gt 0) { $have[$_.Substring($i + 1)] = [int64]$_.Substring(0, $i) }
}

$files = @(Get-ChildItem -LiteralPath $root -Recurse -File -Filter *.mp3)
Write-Host "$($files.Count) MP3s in $root -> $dest on $serial"
$copied = 0; $skipped = 0; $failed = 0; $bytes = 0; $inRow = 0
$started = Get-Date
foreach ($f in $files) {
    $rel = $f.FullName.Substring($root.Length).TrimStart('\') -replace '\\', '/'
    $target = "$dest/$rel"
    if ($have.ContainsKey($target) -and $have[$target] -eq $f.Length) { $skipped++; continue }
    $ok = $false
    for ($try = 0; $try -lt 3 -and -not $ok; $try++) {
        if ($try -gt 0) {
            # The link dropped (the headset slept, Wi-Fi blipped, or something stopped adb's
            # server): start it again, reconnect and try once more.
            Start-Sleep -Seconds (2 * $try)
            adb start-server 2>&1 | Out-Null
            if ($serial -match ":") { adb connect $serial 2>&1 | Out-Null }
        }
        adb -s $serial push $f.FullName $target 2>&1 | Out-Null
        $ok = $LASTEXITCODE -eq 0
    }
    if ($ok) { $copied++; $bytes += $f.Length; $inRow = 0 } else { $failed++; $inRow++; Write-Host "Failed: $rel" -ForegroundColor Yellow }
    if ($inRow -ge 5) {
        Write-Host "Lost the headset (5 songs in a row failed). Wake it or check its Wi-Fi, then run this again: it carries on where it stopped." -ForegroundColor Red
        break
    }
    if (($copied + $failed) % 25 -eq 0) {
        Write-Host ("  {0} copied ({1:N0} MB), {2} skipped, {3} to go" -f $copied, ($bytes / 1MB), $skipped, ($files.Count - $copied - $skipped - $failed))
    }
}
$secs = [math]::Max(((Get-Date) - $started).TotalSeconds, 1)
Write-Host ("Done: {0} copied ({1:N0} MB in {2:N0} s), {3} already there, {4} failed." -f $copied, ($bytes / 1MB), $secs, $skipped, $failed) -ForegroundColor Green
Write-Host "Restart the app on the Quest to see them (it lists up to 3000 songs)."

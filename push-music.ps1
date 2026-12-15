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

if (-not (Test-Path -LiteralPath $From -PathType Container)) { throw "Folder not found: $From" }
$root = (Resolve-Path -LiteralPath $From).ProviderPath.TrimEnd('\')

function Get-ReadyDevices { adb devices | Select-String "\tdevice$" | ForEach-Object { ($_ -split "\t")[0] } }
$devices = @(Get-ReadyDevices)
$serial = $devices | Where-Object { $_ -notmatch ":" } | Select-Object -First 1
if (-not $serial) { $serial = $devices | Select-Object -First 1 }
if (-not $serial -and (Test-Path $ipFile)) {
    $ip = (Get-Content $ipFile -Raw).Trim()
    adb connect "${ip}:$port" | Out-Null
    $serial = @(Get-ReadyDevices) | Where-Object { $_ -eq "${ip}:$port" } | Select-Object -First 1
}
if (-not $serial) { throw "No headset found. Run .\deploy.ps1 -Wifi once with it on USB, or plug it in." }

$dest = "/sdcard/Music"
if ($Into -ne "") { $dest = "$dest/$($Into.Trim('/'))" }

# What's there already: size and path of every MP3 under Music.
$have = @{}
adb -s $serial shell "find /sdcard/Music -type f -iname '*.mp3' -exec stat -c '%s|%n' {} + 2>/dev/null" | ForEach-Object {
    $i = $_.IndexOf("|")
    if ($i -gt 0) { $have[$_.Substring($i + 1)] = [int64]$_.Substring(0, $i) }
}

$files = @(Get-ChildItem -LiteralPath $root -Recurse -File -Filter *.mp3)
# adb writes its progress to stderr, which Windows PowerShell would turn into a stopping error.
$ErrorActionPreference = "Continue"
Write-Host "$($files.Count) MP3s in $root -> $dest on $serial"
$copied = 0; $skipped = 0; $failed = 0; $bytes = 0
$started = Get-Date
foreach ($f in $files) {
    $rel = $f.FullName.Substring($root.Length).TrimStart('\') -replace '\\', '/'
    $target = "$dest/$rel"
    if ($have.ContainsKey($target) -and $have[$target] -eq $f.Length) { $skipped++; continue }
    adb -s $serial push $f.FullName $target 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { $copied++; $bytes += $f.Length } else { $failed++; Write-Host "Failed: $rel" -ForegroundColor Yellow }
    if (($copied + $failed) % 25 -eq 0) {
        Write-Host ("  {0} copied ({1:N0} MB), {2} skipped, {3} to go" -f $copied, ($bytes / 1MB), $skipped, ($files.Count - $copied - $skipped - $failed))
    }
}
$secs = [math]::Max(((Get-Date) - $started).TotalSeconds, 1)
Write-Host ("Done: {0} copied ({1:N0} MB in {2:N0} s), {3} already there, {4} failed." -f $copied, ($bytes / 1MB), $secs, $skipped, $failed) -ForegroundColor Green
Write-Host "Restart the app on the Quest to see them (it lists up to 3000 songs)."

# Shows the headset's own performance numbers once a second while the game runs, from the Quest
# runtime's log (adb logcat -s VrApi), including what the performance monitor in the game can't
# read: SF, the resolution scale Meta's dynamic resolution picked (1.00 = the default size; it
# goes down when the GPU can't keep up and up when there's room).
# Usage:  .\vrstats.ps1                 stream until Ctrl+C
#         .\vrstats.ps1 -Csv run.csv    also save every line to a CSV file
#
# Columns: FPS shown/target, Stale (frames the runtime had to repeat), GPU% (busy, 0-1), App (the
# game's GPU ms per frame), CPU and GPU (the clock level of each that the runtime picked, from
# the log's "CPU4/GPU=c/g": higher is faster, hotter and hungrier; Meta says the Quest 3's top
# GPU level, 5, needs dynamic resolution on), Fov (foveation level), SF (the dynamic resolution
# scale) and Eye (the game's render size per eye times SF, from the game's own
# "Stats:" line, which also says whether this build has dynamic resolution: "dynres on/off").
param([string]$Csv)

$ErrorActionPreference = "Continue"
$serial = adb devices | Select-Object -Skip 1 | Where-Object { $_ -match "\tdevice$" } | ForEach-Object { $_.Split("`t")[0] } | Select-Object -First 1
if (-not $serial) { Write-Host "No headset connected (try .\deploy.ps1 to reconnect)." -ForegroundColor Yellow; exit 1 }

function Get-Field([string]$line, [string]$key) {
    $m = [regex]::Match($line, "(?:^|[,\s])$key=([^,\s]+)")
    if ($m.Success) { return $m.Groups[1].Value } else { return "?" }
}

$render = $null   # the game's render size per eye, from its Stats line
$dynres = "?"
if ($Csv) { "time,fps,stale,gpu_busy,app_ms,cpu_level,gpu_level,fov,sf,eye_w,eye_h,dynres" | Set-Content -Path $Csv -Encoding ascii }
Write-Host ("{0,-8} {1,-7} {2,-5} {3,-5} {4,-8} {5,-3} {6,-3} {7,-4} {8,-5} {9}" -f "Time", "FPS", "Stale", "GPU%", "App", "CPU", "GPU", "Fov", "SF", "Eye") -ForegroundColor Cyan
adb -s $serial logcat -T 1 -s VrApi godot | ForEach-Object {
    $line = [string]$_
    if ($line -match "Stats: .*render (\d+)x(\d+) x[\d.]+(?: \(dynres (\w+)\))?") {
        $render = @([int]$Matches[1], [int]$Matches[2])
        if ($Matches[3]) { $dynres = $Matches[3] }
        return
    }
    if ($line -notmatch "FPS=") { return }
    $fps = Get-Field $line "FPS"
    $stale = Get-Field $line "Stale"
    $gpu = Get-Field $line "GPU%"
    $app = (Get-Field $line "App") -replace "ms$", ""
    $lv = [regex]::Match($line, "CPU\d*/GPU=(\d+)/(\d+)")
    $cpuLvl = $lv.Groups[1].Value; $gpuLvl = $lv.Groups[2].Value
    $fov = Get-Field $line "Fov"
    $sf = Get-Field $line "SF"
    $eye = ""
    $ew = ""; $eh = ""
    if ($render -and $sf -ne "?") {
        $ew = [math]::Round($render[0] * [double]$sf); $eh = [math]::Round($render[1] * [double]$sf)
        $eye = "${ew}x$eh (dynres $dynres)"
    } elseif ($render) {
        $eye = "$($render[0])x$($render[1]) (dynres $dynres)"
    }
    $time = Get-Date -Format "HH:mm:ss"
    $color = if ($sf -ne "?" -and [double]$sf -lt 0.995) { "Yellow" } else { "Gray" }
    Write-Host ("{0,-8} {1,-7} {2,-5} {3,-5} {4,-8} {5,-3} {6,-3} {7,-4} {8,-5} {9}" -f $time, $fps, $stale, $gpu, $app, $cpuLvl, $gpuLvl, $fov, $sf, $eye) -ForegroundColor $color
    if ($Csv) { "$time,$fps,$stale,$gpu,$app,$cpuLvl,$gpuLvl,$fov,$sf,$ew,$eh,$dynres" | Add-Content -Path $Csv -Encoding ascii }
}

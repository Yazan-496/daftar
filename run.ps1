# Launches the app on BlueStacks.
#
# Plain `flutter run -d 127.0.0.1:5555` works too. This script only adds two
# conveniences: reconnecting adb (BlueStacks drops it on every restart) and
# -Clean for when a previous build left a Gradle daemon holding the lock.
#
# Usage:
#   .\run.ps1            # debug mode, hot reload enabled
#   .\run.ps1 -Release   # release mode, no hot reload
#   .\run.ps1 -Clean     # kill stale Gradle daemons and clear the lock first
#
# Do NOT build through a junction such as C:\ayham_test. Gradle resolves the
# real and linked paths to different lock files and deadlocks against itself
# with "Timeout waiting to lock build logic queue".
#
# If a build ever fails inside a package build hook with a truncated path like
# 'C:\Users\Yazan' -- that is the space in the profile path breaking an
# unquoted native-assets hook. Fix it once with:  setx PUB_CACHE C:\pubcache

param(
    [switch]$Release,
    [switch]$Clean,
    [string]$Device = '127.0.0.1:5555'
)

$ErrorActionPreference = 'Stop'
$adb = 'C:\Android\platform-tools\adb.exe'

# A Gradle daemon that outlives an interrupted build keeps holding the project
# lock, and the next build fails after ~80s rather than waiting it out.
if ($Clean) {
    Write-Host 'Killing stale Gradle daemons...' -ForegroundColor Yellow
    Get-Process java, dart -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 3
    Remove-Item "$PSScriptRoot\android\.gradle" -Recurse -Force -ErrorAction SilentlyContinue
}

if (-not (& $adb devices | Select-String "$Device\s+device")) {
    Write-Host "Connecting to BlueStacks at $Device ..." -ForegroundColor Yellow
    & $adb connect $Device | Out-Null
    Start-Sleep -Seconds 2
}

if (-not (& $adb devices | Select-String "$Device\s+device")) {
    Write-Host "Could not reach $Device." -ForegroundColor Red
    Write-Host 'Start BlueStacks (Pie64 instance) and confirm ADB is enabled in its settings.'
    exit 1
}

Set-Location $PSScriptRoot
$mode = if ($Release) { '--release' } else { '--debug' }
Write-Host "Running on $Device ($mode)" -ForegroundColor Green
flutter run -d $Device $mode

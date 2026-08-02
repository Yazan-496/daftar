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
# If a build ever fails with a truncated path like 'C:\Users\Yazan' is not
# recognized -- a space in some path reached cmd.exe unquoted. Dart's
# Process.run(runInShell: true) escapes arguments but not the executable, and
# the native-assets hook runner spawns the Dart SDK binary that way. Two paths
# feed it, and both must be space-free:
#   PUB_CACHE     -- fix once with:  setx PUB_CACHE C:\pubcache
#   FLUTTER_ROOT  -- why this script calls flutter through C:\flutter (a
#                    symlink to C:\Users\Yazan Ad\develop\flutter) instead of
#                    whichever flutter.bat happens to be on PATH.

param(
    [switch]$Release,
    [switch]$Clean,
    [string]$Device = '127.0.0.1:5555'
)

$ErrorActionPreference = 'Stop'
$adb = 'C:\Android\platform-tools\adb.exe'
$flutter = 'C:\flutter\bin\flutter.bat'

if (-not (Test-Path $flutter)) {
    Write-Host "$flutter is missing." -ForegroundColor Red
    Write-Host 'Recreate the space-free link (elevated shell):'
    Write-Host '  New-Item -ItemType SymbolicLink -Path C:\flutter -Target "C:\Users\Yazan Ad\develop\flutter"'
    exit 1
}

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

# Ten free entries while developing, so the free/full boundary can be reached in
# a minute instead of an afternoon. Release builds get the real number from the
# default in lib/core/licence.dart -- this override never reaches a customer.
$limit = '--dart-define=FREE_ENTRIES=10'

Write-Host "Running on $Device ($mode, free limit 10)" -ForegroundColor Green
& $flutter run -d $Device $mode $limit

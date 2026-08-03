# Everything that builds or runs دفتر الحسابات.
#
# One script rather than a page of flutter invocations, because the flags are
# not optional here: this machine needs a space-free SDK path, a release needs
# obfuscation and symbols, and the free-entry limit differs between a build for
# testing and a build for a customer. Typing them by hand is how a release ends
# up carrying the testing limit, and that is invisible in the APK afterwards.
#
# Usage:
#   .\run.ps1                          # run on BlueStacks, debug, free limit 10
#   .\run.ps1 -Device bf517e0          # run on a real phone
#   .\run.ps1 -Clean                   # kill stale Gradle daemons first
#
#   .\run.ps1 -Build                   # debug APK, free limit 10
#   .\run.ps1 -Build -Release -Version 1.2.0
#                                      # signed, obfuscated APK for customers
#
#   .\run.ps1 -Analyze                 # flutter analyze, must be clean
#   .\run.ps1 -Icons                   # regenerate every launcher icon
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
    [switch]$Build,
    [switch]$Clean,
    [switch]$Analyze,
    [switch]$Icons,
    [string]$Device = '127.0.0.1:5555',
    [string]$Version = '1.0.0',

    # The Web application OAuth client id from the same Google Cloud project.
    #
    # Android's Credential Manager authenticates against a *server* client and
    # hands back a token minted for it, so Drive sign-in fails without this even
    # though the app is also registered as an Android client. Public, not a
    # secret: the package name and signing fingerprint are what gate the request.
    #
    # One value for every build. A Web client carries no fingerprint, so there
    # is no debug/release pair here -- the two Android client entries in Google
    # Cloud do that job, and the app never names them: Google matches them from
    # the APK's own package name and signature.
    #
    # The client *secret* that Google showed alongside this id is not used and
    # must never be put in a build. Android authenticates with the id alone, and
    # a secret inside an APK is readable by anyone holding the APK.
    [string]$GoogleServerClientId =
        '179685997419-eg8o4sjnoc40mvrh6vimk2gjar14hqdk.apps.googleusercontent.com',

    # The real number by default, so what you run matches what a customer gets.
    # Pass a small one to reach the free/full boundary in a minute instead of an
    # afternoon:  .\run.ps1 -FreeEntries 10
    #
    # A release ignores this entirely and takes the value from Limits.freeEntries,
    # so a testing limit cannot reach a customer however this is invoked.
    [int]$FreeEntries = 100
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

Set-Location $PSScriptRoot

if ($Icons) {
    python tools\make_icon.py
    exit $LASTEXITCODE
}

if ($Analyze) {
    & $flutter analyze
    exit $LASTEXITCODE
}

# A Gradle daemon that outlives an interrupted build keeps holding the project
# lock, and the next build fails after ~80s rather than waiting it out.
if ($Clean) {
    Write-Host 'Killing stale Gradle daemons...' -ForegroundColor Yellow
    Get-Process java, dart -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 3
    Remove-Item "$PSScriptRoot\android\.gradle" -Recurse -Force -ErrorAction SilentlyContinue
}

if ($Build) {
    if ($Release) {
        if (-not $Version) {
            Write-Host 'A release needs -Version, e.g. .\run.ps1 -Build -Release -Version 1.2.0' -ForegroundColor Red
            Write-Host 'It is what the app reports to the panel, and what tells you which'
            Write-Host 'build a customer is running months from now.'
            exit 1
        }

        # Symbols per version, because a crash report from 1.1.0 is unreadable
        # against 1.2.0's mapping. Keep this folder for every build you hand out.
        $symbols = "build\symbols\v$Version"

        Write-Host "Building release $Version (obfuscated, symbols in $symbols)" -ForegroundColor Green
        & $flutter build apk --release `
            --dart-define=APP_VERSION=$Version `
            --dart-define=GOOGLE_SERVER_CLIENT_ID=$GoogleServerClientId `
            --obfuscate --split-debug-info=$symbols
        exit $LASTEXITCODE
    }

    Write-Host "Building debug APK (free limit $FreeEntries)" -ForegroundColor Green
    & $flutter build apk --debug `
        --dart-define=FREE_ENTRIES=$FreeEntries `
        --dart-define=GOOGLE_SERVER_CLIENT_ID=$GoogleServerClientId
    exit $LASTEXITCODE
}

# --- running on a device ----------------------------------------------------

if (-not (& $adb devices | Select-String "$Device\s+device")) {
    Write-Host "Connecting to $Device ..." -ForegroundColor Yellow
    & $adb connect $Device | Out-Null
    Start-Sleep -Seconds 2
}

if (-not (& $adb devices | Select-String "$Device\s+device")) {
    Write-Host "Could not reach $Device." -ForegroundColor Red
    Write-Host 'Start BlueStacks (Pie64 instance) and confirm ADB is enabled in its settings,'
    Write-Host 'or accept the USB debugging prompt on the phone.'
    exit 1
}

$mode = if ($Release) { '--release' } else { '--debug' }
Write-Host "Running on $Device ($mode, free limit $FreeEntries)" -ForegroundColor Green
& $flutter run -d $Device $mode `
    "--dart-define=FREE_ENTRIES=$FreeEntries" `
    "--dart-define=GOOGLE_SERVER_CLIENT_ID=$GoogleServerClientId"

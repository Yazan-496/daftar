# Fetches a Maven artifact by hand into the local file repo at C:\localmaven.
#
# Gradle's HTTP client stalls mid-transfer on this connection and fails with
# "Read timed out" after 30-45 minutes, while Invoke-WebRequest downloads the
# same file reliably. When a build fails on a specific artifact, pass its
# coordinates here and re-run the build -- android/settings.gradle.kts lists
# C:\localmaven first, so the local copy wins.
#
# Usage:
#   .\tools\fetch-artifact.ps1 com.android.tools.build:bundletool:1.18.3
#   .\tools\fetch-artifact.ps1 com.android.tools.build:gradle:9.0.1

param(
    [Parameter(Mandatory = $true)]
    [string]$Coordinates,

    [string]$Repo = 'C:\localmaven',
    [string]$Source = 'https://maven.aliyun.com/repository/google'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$parts = $Coordinates -split ':'
if ($parts.Count -ne 3) {
    throw "Expected group:artifact:version, got '$Coordinates'"
}
$group, $artifact, $version = $parts

$relative = "$($group -replace '\.','/')/$artifact/$version"
$target = Join-Path $Repo ($relative -replace '/', '\')
New-Item -ItemType Directory -Force $target | Out-Null

foreach ($ext in @('jar', 'pom')) {
    $name = "$artifact-$version.$ext"
    $out = Join-Path $target $name

    if (Test-Path $out) {
        Write-Host "have  $name" -ForegroundColor DarkGray
        continue
    }

    try {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        Invoke-WebRequest "$Source/$relative/$name" -OutFile $out -TimeoutSec 900
        $sw.Stop()
        $mb = (Get-Item $out).Length / 1MB
        Write-Host ("ok    {0}  {1:N1} MB in {2:N0}s" -f $name, $mb, $sw.Elapsed.TotalSeconds) -ForegroundColor Green
    }
    catch {
        # A missing .pom is normal for some artifacts; a missing .jar is not.
        Remove-Item $out -ErrorAction SilentlyContinue
        $colour = if ($ext -eq 'jar') { 'Red' } else { 'DarkGray' }
        Write-Host "miss  $name" -ForegroundColor $colour
    }
}

param([string]$Godot = 'godot')

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$testDataRoot = Join-Path $repoRoot '.godot\hit-zone-test-profile'
New-Item -ItemType Directory -Force $testDataRoot | Out-Null
$previousAppData = $env:APPDATA
try {
    # Keep synthetic profiles and scores separate from the player's real saves.
    $env:APPDATA = $testDataRoot
    & $Godot --headless --path $repoRoot --import
    if ($LASTEXITCODE -ne 0) { throw 'Godot import failed.' }
    $testLog = Join-Path $testDataRoot 'hit-zone-tests.log'
    & $Godot --headless --path $repoRoot --script res://tests/hit_zone_test.gd --quit-after 100000 --log-file $testLog
    $engineExitCode = $LASTEXITCODE
    $logText = Get-Content -LiteralPath $testLog -Raw
    if ($engineExitCode -ne 0 -or $logText -notmatch 'HIT ZONE TESTS: \d+ checks, 0 failures' -or $logText -match 'SCRIPT ERROR|FAIL:') {
        throw "Hit zone tests did not pass. Read $testLog"
    }
} finally {
    $env:APPDATA = $previousAppData
}

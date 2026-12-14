param([string]$Godot = 'godot')

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$testDataRoot = Join-Path $repoRoot '.godot\auto-calibration-test-profile'
New-Item -ItemType Directory -Force $testDataRoot | Out-Null
$previousAppData = $env:APPDATA
try {
    # Keep synthetic profiles and scores separate from the player's real saves.
    # --fixed-fps 60 makes the simulated player's timing exact.
    $env:APPDATA = $testDataRoot
    & $Godot --headless --path $repoRoot --import
    if ($LASTEXITCODE -ne 0) { throw 'Godot import failed.' }
    $testLog = Join-Path $testDataRoot 'auto-calibration-tests.log'
    & $Godot --headless --path $repoRoot --script res://tests/auto_calibration_test.gd --fixed-fps 60 --quit-after 200000 --log-file $testLog
    $engineExitCode = $LASTEXITCODE
    $logText = Get-Content -LiteralPath $testLog -Raw
    if ($engineExitCode -ne 0 -or $logText -notmatch 'AUTO CALIBRATION TESTS: \d+ checks, 0 failures' -or $logText -match 'SCRIPT ERROR|FAIL:') {
        throw "Auto calibration tests did not pass. Read $testLog"
    }
} finally {
    $env:APPDATA = $previousAppData
}

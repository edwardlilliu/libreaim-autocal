param([string]$Godot = 'godot')

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$testDataRoot = Join-Path $repoRoot '.godot\sensitivity-test-profile'
New-Item -ItemType Directory -Force $testDataRoot | Out-Null
$previousAppData = $env:APPDATA
try {
    # Keep synthetic profiles and scores separate from the player's real saves.
    $env:APPDATA = $testDataRoot
    & $Godot --headless --path $repoRoot --import
    if ($LASTEXITCODE -ne 0) { throw 'Godot import failed.' }
    foreach ($phase in @('calibration', 'reload')) {
        $testLog = Join-Path $testDataRoot "sensitivity-$phase.log"
        $engineArgs = @('--headless', '--path', $repoRoot, '--script', 'res://tests/sensitivity_calibration_test.gd', '--quit-after', '100000', '--log-file', $testLog)
        $summary = 'SENSITIVITY TESTS'
        if ($phase -eq 'reload') {
            $engineArgs += @('--', '--verify-reload')
            $summary = 'SENSITIVITY RELOAD TESTS'
        }
        & $Godot @engineArgs
        $engineExitCode = $LASTEXITCODE
        $logText = Get-Content -LiteralPath $testLog -Raw
        if ($engineExitCode -ne 0 -or $logText -notmatch "${summary}: \d+ checks, 0 failures" -or $logText -match 'SCRIPT ERROR|FAIL:') {
            throw "Sensitivity $phase tests did not pass. Read $testLog"
        }
    }
} finally {
    $env:APPDATA = $previousAppData
}

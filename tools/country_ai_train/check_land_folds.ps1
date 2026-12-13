# Run in an x64 MSVC developer shell after setting up Emscripten.
param(
    [Parameter(Mandatory)][string]$Folder,
    [Parameter(Mandatory)][string]$ReportSha,
    [Parameter(Mandatory)][string]$Python,
    [Parameter(Mandatory)][string]$Browser,
    [Parameter(Mandatory)][string]$Compiler
)
$ErrorActionPreference = 'Stop'
$manifest = Join-Path $Folder 'report.json'
if ((Get-FileHash -LiteralPath $manifest -Algorithm SHA256).Hash -ne $ReportSha) {
    throw 'Unexpected fold manifest'
}
$report = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
if ($report.held_out_scope -ne 'whole_network' -or $report.release_authorized -ne $false -or
    $report.training_only -ne $true -or $report.folds.Count -lt 4) {
    throw 'Expected a training-only whole-network report'
}
$prev = 0
foreach ($fold in $report.folds) {
    $seed = [long]$fold.held
    if ($seed -le $prev -or [string]$seed -cne [string]$fold.held) { throw 'Invalid world order' }
    $prev = $seed
    $models = Join-Path $Folder ([string]$seed)
    foreach ($name in 'linear','tiny','small') {
        $entry = $fold.models.$name
        if ((Get-FileHash -LiteralPath (Join-Path $models "$name.pkml")).Hash -ne $entry.sha -or
            (Get-FileHash -LiteralPath (Join-Path $models "$name.vectors")).Hash -ne $entry.vectors) {
            throw "Fold artifacts changed: $seed $name"
        }
    }
    Write-Output "SEED=$seed"
    & (Join-Path $PSScriptRoot 'check_vectors.ps1') -Models $models
    if ($LASTEXITCODE -ne 0) { throw "Native check failed: $seed" }
    & $Python (Join-Path $PSScriptRoot 'browser_test.py') $models --compiler $Compiler --browser $Browser
    if ($LASTEXITCODE -ne 0) { throw "Browser check failed: $seed" }
}
if ((Get-FileHash -LiteralPath $manifest).Hash -ne $ReportSha) { throw 'Manifest changed during execution' }

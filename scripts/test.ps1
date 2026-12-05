# Wszystkie testy w kontenerach (docs/spec/12-kontenery.md, sekcja 3). Kod wyjscia != 0 przy pierwszej porazce.
#   scripts\test.ps1            test-rust, test-web, scenariusz E2E
#   scripts\test.ps1 -Mobile    dodatkowo test-mobile (flutter analyze/test; duzy obraz)
# Windows PowerShell 5.1.
param(
    [switch]$Mobile
)
Set-Location (Join-Path $PSScriptRoot '..')

function Invoke-Compose {
    & docker compose @args
    return $LASTEXITCODE
}

$rc = Invoke-Compose --profile test run --rm test-rust
if ($rc -ne 0) { exit $rc }
$rc = Invoke-Compose --profile test run --rm test-web
if ($rc -ne 0) { exit $rc }
if ($Mobile) {
    $rc = Invoke-Compose --profile test run --rm test-mobile
    if ($rc -ne 0) { exit $rc }
}
$status = Invoke-Compose --profile test up --build --abort-on-container-exit --exit-code-from e2e e2e server
$null = Invoke-Compose --profile test down
exit $status

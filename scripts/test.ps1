# Wszystkie testy w kontenerach (docs/spec/12-kontenery.md, sekcja 3). Kod wyjscia != 0 przy pierwszej porazce.
#   scripts\test.ps1            test-rust, test-web, scenariusz E2E z restartem serwera (14/14)
#   scripts\test.ps1 -Mobile    dodatkowo test-mobile (flutter analyze/test; duzy obraz)
#   scripts\test.ps1 -OnlyE2E   tylko scenariusz E2E z restartem serwera
# Parametry: -Project (projekt compose, domyslnie nazwa katalogu), -E2EPort (port hosta serwera E2E, 18080).
# E2E dziala w osobnym projekcie "<projekt>-e2e" (wlasna baza; porzadkowanie nie dotyka cache'ow budowania).
# Windows PowerShell 5.1.
param(
    [switch]$Mobile,
    [switch]$OnlyE2E,
    [string]$Project = (Split-Path (Join-Path $PSScriptRoot '..') -Leaf).ToLower(),
    [int]$E2EPort = 18080
)
Set-Location (Join-Path $PSScriptRoot '..')

function Invoke-Dc {
    & docker compose -p $Project @args | Out-Host
    return $LASTEXITCODE
}
function Invoke-E2e {
    $env:SZ_PORT = "$E2EPort"
    $env:SZ_REAL_DRIVERS_ONLY = "false" # symulator w E2E jezdzi kierowcami demo
    $env:SZ_SCENARIO = "warszawa.json"
    & docker compose -p "$Project-e2e" --profile test @args | Out-Host
    return $LASTEXITCODE
}

# E2E: kroki 1-10 i 12-14 robi usluga e2e (--assert); krok 11 (restart) robi ten skrypt:
# zapis stanu -> restart kontenera serwera (ta sama baza) -> porownanie.
function Invoke-E2eSuite {
    # Stan przed restartem leży na wolumenie e2e-state (bez montowania ścieżek hosta).
    $steps = @(
        @('up', '-d', '--build', '--wait', 'server'),
        @('run', '--rm', 'e2e'),
        @('run', '--rm', 'e2e', 'check-state', '--server', 'http://server:8080', '--save', '/state/state.json'),
        @('restart', 'server'),
        @('up', '-d', '--wait', 'server'),
        @('run', '--rm', 'e2e', 'check-state', '--server', 'http://server:8080', '--compare', '/state/state.json')
    )
    $rc = 0
    try {
        foreach ($s in $steps) {
            $rc = Invoke-E2e @s
            if ($rc -ne 0) { break }
        }
        if ($rc -eq 0) {
            Write-Host 'E2E: zielone (14/14; krok 11 - restart kontenera serwera - sprawdzony: stan po restarcie identyczny).'
        }
    } finally {
        $null = Invoke-E2e down -v
    }
    return $rc
}

if (-not $OnlyE2E) {
    $rc = Invoke-Dc --profile test run --rm test-rust
    if ($rc -ne 0) { exit $rc }
    $rc = Invoke-Dc --profile test run --rm test-web
    if ($rc -ne 0) { exit $rc }
    if ($Mobile) {
        $rc = Invoke-Dc --profile test run --rm test-mobile
        if ($rc -ne 0) { exit $rc }
    }
}
exit (Invoke-E2eSuite)

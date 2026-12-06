# Laduje dane wyjsciowe pokazu (data\scenario\dane-demo.json) do dzialajacego serwera:
# otwarte potrzeby, pozycje ciezarowek, utrudnienia, komunikaty, stany magazynow i ruch mesh.
#   scripts\dane.ps1 [-Reset]     -Reset najpierw przywraca czysty scenariusz (demo/reset)
# Domyslnie uruchamia seeder z obrazu Dockera (profil tools); bez Dockera: $env:SZ_NATIVE=1 (potrzebny Rust).
# Zmienne: SZ_URL (adres serwera dla trybu natywnego, domyslnie http://localhost:8080), SZ_NATIVE=1.
# Nie tworzy zlecen i nie nadaje rol; telefony kierowcow rejestruje sie osobno. Windows PowerShell 5.1.
param(
    [switch]$Reset
)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$extra = @()
if ($Reset) { $extra += '--reset' }

if ($env:SZ_NATIVE -eq '1') {
    $url = if ($env:SZ_URL) { $env:SZ_URL } else { 'http://localhost:8080' }
    & cargo run -q --manifest-path server/Cargo.toml -p sz-sim -- seed --server $url --data data --file data/scenario/dane-demo.json @extra
} else {
    # Argumenty po nazwie uslugi zastepuja jej polecenie, wiec podajemy je w calosci.
    & docker compose --profile tools run --rm seed seed --server http://server:8080 --data /app/data --file /app/data/scenario/dane-demo.json @extra
}
exit $LASTEXITCODE

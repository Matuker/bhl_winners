# Pokaz na prawdziwych telefonach: serwer + panel; zlecenia ida tylko do kierowcow z nadana rola na telefonie.
# -Sim: zamiast tego pelne demo bez telefonow (symulowane telefony w petli, profil demo).
# Czeka, az GET /v1/bootstrap zwroci 200, i wypisuje adresy.
# Zatrzymanie: docker compose --profile demo down   (czysty start, kasuje dziennik: docker compose down -v)
# Parametry: -Port (port hosta sztabu, domyslnie 8080), -PortDispatch (spedycja, 8081), -PortTopology (topologia, 8082), -WaitSeconds (domyslnie 300), -NoBuild.
# Zmienna srodowiskowa SZ_COMPOSE_PROJECT (opcjonalnie): nazwa projektu compose.
# Windows PowerShell 5.1.
param(
    [int]$Port = 8080,
    [int]$PortDispatch = 8081,
    [int]$PortTopology = 8082,
    [int]$WaitSeconds = 300,
    [switch]$NoBuild,
    [switch]$Sim
)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

$env:SZ_PORT = "$Port"
$env:SZ_PORT_DISPATCH = "$PortDispatch"
$env:SZ_PORT_TOPOLOGY = "$PortTopology"
$composeArgs = @('compose')
if ($env:SZ_COMPOSE_PROJECT) { $composeArgs += @('-p', $env:SZ_COMPOSE_PROJECT) }
if ($Sim) {
    # Symulator gra kierowcow demo, wiec serwer musi przydzielac zlecenia takze im.
    $env:SZ_REAL_DRIVERS_ONLY = "false"
    $env:SZ_SCENARIO = "warszawa.json"
    $composeArgs += @("--profile", "demo", "up", "-d")
} else {
    $composeArgs += @("up", "-d")
}
if (-not $NoBuild) { $composeArgs += '--build' }
if (-not $Sim) { $composeArgs += "server" }
& docker @composeArgs
if ($LASTEXITCODE -ne 0) { Write-Host "docker compose up zakonczylo sie kodem $LASTEXITCODE"; exit $LASTEXITCODE }

$url = "http://localhost:$Port/v1/bootstrap"
Write-Host "Czekam na $url (do $WaitSeconds s)..."
$code = 0
$deadline = (Get-Date).AddSeconds($WaitSeconds)
while ((Get-Date) -lt $deadline) {
    try {
        $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 3
        $code = [int]$r.StatusCode
    } catch {
        $code = 0
    }
    if ($code -eq 200) { break }
    Start-Sleep -Seconds 1
}
if ($code -ne 200) {
    Write-Host "Serwer nie odpowiedzial 200 w $WaitSeconds s. Logi: docker compose logs server"
    exit 1
}

Write-Host ''
Write-Host 'Serwer dziala (200).'
Write-Host "  Sztab centralny:  http://localhost:$Port/"
Write-Host "  Spedycja:         http://localhost:$PortDispatch/"
Write-Host "  Topologia:        http://localhost:$PortTopology/"
Write-Host ''
Write-Host "Adres serwera dla telefonow (ta sama siec, zapora musi przepuszczac port $Port; porty $PortDispatch i $PortTopology tylko przy otwieraniu Spedycji i Topologii z innego komputera):"
$ips = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.IPAddress -notmatch '^(127\.|169\.254\.)' -and $_.InterfaceAlias -notmatch 'vEthernet|WSL|Loopback|Docker' } |
    ForEach-Object { $_.IPAddress })
if ($ips.Count -eq 0) {
    Write-Host '  (nie wykryto adresu IP; sprawdz ipconfig)'
} else {
    foreach ($ip in $ips) { Write-Host "  http://${ip}:$Port" }
}
Write-Host ''
Write-Host 'Logi: docker compose logs -f   Stop: docker compose --profile demo down'

# Zapis i przywrocenie calego stanu serwera (docs/spec/11, "Stan przed testami"). Windows PowerShell 5.1.
#   scripts\stan.ps1 zapisz [plik]          zapisuje migawke (domyslnie data\snapshots\stan-<RRRRMMDD-GGMMSS>.json)
#   scripts\stan.ps1 przywroc <plik> [-Yes] przywraca stan z migawki (pyta o potwierdzenie, -Yes pomija pytanie)
# Zmienna: SZ_URL (adres serwera, domyslnie http://localhost:8080).
param(
    [Parameter(Position = 0)][string]$Command = '',
    [Parameter(Position = 1)][string]$File = '',
    [Alias('y')][switch]$Yes
)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$url = if ($env:SZ_URL) { $env:SZ_URL } else { 'http://localhost:8080' }
$headers = @{ 'X-Actor' = 'hq' }
$utf8 = New-Object System.Text.UTF8Encoding($false)

switch ($Command) {
    'zapisz' {
        if (-not $File) { $File = "data\snapshots\stan-$(Get-Date -Format 'yyyyMMdd-HHmmss').json" }
        $dir = Split-Path $File -Parent
        if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
        $resp = Invoke-WebRequest -UseBasicParsing -Uri "$url/api/demo/snapshot" -Headers $headers
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($resp.Content)
        if ($resp.RawContentStream) { $bytes = $resp.RawContentStream.ToArray() }
        [System.IO.File]::WriteAllBytes((Join-Path (Get-Location) $File), $bytes)
        $doc = $utf8.GetString($bytes) | ConvertFrom-Json
        Write-Host "Zapisano migawke: $File"
        Write-Host ("Zdarzen: {0}, zlecen: {1}, otwartych potrzeb: {2}, urzadzen prawdziwych: {3}" -f $doc.summary.events, $doc.summary.orders, $doc.summary.needs_open, $doc.summary.real_devices)
    }
    'przywroc' {
        if (-not $File -or -not (Test-Path $File)) { Write-Error 'Uzycie: scripts\stan.ps1 przywroc <plik> [-Yes]'; exit 2 }
        if (-not $Yes) {
            Write-Host "To zastapi caly stan serwera $url stanem z pliku $File (zlecenia, potrzeby i stany magazynow z testow przepadna)."
            $ans = Read-Host 'Kontynuowac? [t/N]'
            if ($ans -notmatch '^(t|tak|y|yes)$') { Write-Host 'Przerwano.'; exit 1 }
        }
        $body = [System.IO.File]::ReadAllBytes((Resolve-Path $File).Path)
        try {
            $r = Invoke-RestMethod -Method Post -Uri "$url/api/demo/restore" -Headers $headers -ContentType 'application/json' -Body $body
        } catch {
            Write-Host "Przywracanie nie powiodlo sie: $($_.Exception.Message)"
            if ($_.ErrorDetails -and $_.ErrorDetails.Message) { Write-Host $_.ErrorDetails.Message }
            exit 1
        }
        Write-Host ("Stan przywrocony: zdarzen {0}, urzadzen prawdziwych {1}, oczekujacych prosb {2}." -f $r.events, $r.real_devices, $r.pending_enrollments)
    }
    default {
        Write-Host 'Uzycie: scripts\stan.ps1 zapisz [plik] | przywroc <plik> [-Yes]'
        exit 2
    }
}

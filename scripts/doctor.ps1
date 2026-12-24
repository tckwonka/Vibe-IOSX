# Prueft, ob auf diesem PC alles fuer scripts/run.ps1 da ist. Aendert nichts.
$root = Split-Path $PSScriptRoot
$bad = 0
function Test-Item2([string]$Name, [bool]$Ok, [string]$Hint) {
    if ($Ok) { "OK      $Name" } else { "FEHLT   $Name  ->  $Hint"; $script:bad++ }
}
$file = Join-Path $root 'config.local.json'
Test-Item2 'config.local.json' (Test-Path $file) 'config.example.json kopieren und Pfade anpassen'
if (-not (Test-Path $file)) { exit 1 }
$c = Get-Content $file -Raw | ConvertFrom-Json
Set-Location $root
Test-Item2 'Python (py)' ([bool](Get-Command py -ErrorAction SilentlyContinue)) 'https://www.python.org'
Test-Item2 'GitHub CLI' (Test-Path $c.gh) 'gh nach .tools/gh legen'
if (Test-Path $c.gh) { & $c.gh auth status *> $null; Test-Item2 'GitHub angemeldet' ($LASTEXITCODE -eq 0) 'gh auth login' }
Test-Item2 'vphone-App' (Test-Path (Join-Path $c.vphoneApp 'vphoned.py')) 'vphone-windows entpacken'
Test-Item2 'Testtelefon' (Test-Path (Join-Path $c.phone 'Disk.img')) 'vphone-make.ps1 ausfuehren'
Test-Item2 'Telefon ausserhalb des Repositories' (-not ([IO.Path]::GetFullPath($c.phone)).StartsWith($root + '\', 'OrdinalIgnoreCase')) 'Ordner verschieben'
Test-Item2 'Gast-Image' (Test-Path $c.guest) 'scripts/wsl-build-phone.sh und make_guest.py'
exit [int]($bad -gt 0)

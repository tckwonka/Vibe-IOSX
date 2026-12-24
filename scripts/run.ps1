# Baut die IPA fuer einen Stand auf GitHub, prueft sie und testet sie auf dem vphone-Telefon.
#   scripts/run.ps1 -Ref main             neuer Build
#   scripts/run.ps1 -RunId 123456         vorhandener Build, muss zum Commit von -Ref gehoeren
param([string]$Ref = 'main', [string]$RunId, [ValidateSet('se', 'jit')][string]$Variant = 'se', [switch]$Guest, [switch]$KeepPhone)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot; Set-Location $root
$c = Get-Content config.local.json -Raw | ConvertFrom-Json
$gh = (Resolve-Path $c.gh).Path
$sha = & $gh api "repos/$($c.repo)/commits/$Ref" --jq .sha
if ($LASTEXITCODE) { throw "Stand $Ref nicht gefunden" }

if (-not $RunId) {
    $id = 'run-' + [guid]::NewGuid().ToString('N').Substring(0, 10)
    & $gh workflow run build-ipa.yml -R $c.repo --ref $Ref -f "variant=$Variant" -f "request_id=$id"
    if ($LASTEXITCODE) { throw 'Build konnte nicht gestartet werden' }
    # Nur der Lauf mit genau dieser Kennung zaehlt, nie der letzte erfolgreiche
    for ($i = 0; $i -lt 20 -and -not $RunId; $i++) {
        Start-Sleep 3
        $runs = & $gh run list -R $c.repo --workflow build-ipa.yml -L 10 --json databaseId,displayTitle | Out-String | ConvertFrom-Json
        $RunId = $runs | Where-Object { $_.displayTitle.EndsWith($id) } | ForEach-Object { $_.databaseId }
    }
    if (-not $RunId) { throw "Lauf $id nicht gefunden" }
    & $gh run watch $RunId -R $c.repo --interval 30 --exit-status | Out-Null
    if ($LASTEXITCODE) { throw "Build $RunId fehlgeschlagen" }
}
$out = Join-Path $root "reports/vphone-$RunId"
if (Test-Path "$out/ipa") { Remove-Item "$out/ipa" -Recurse -Force }
& $gh run download $RunId -R $c.repo -n "PureDarwinPhone-$Variant-$sha-$RunId" -D "$out/ipa"
if ($LASTEXITCODE) { throw "Lauf $RunId hat keine IPA fuer $sha" }
$build = Get-Content "$out/ipa/build.json" -Raw | ConvertFrom-Json
if ($build.project_sha -ne $sha -or $build.run_id -ne $RunId) { throw 'IPA gehoert nicht zum bestellten Lauf' }
$sum = (Get-Content "$out/ipa/PureDarwinPhone.ipa.sha256").Split(' ')[0]
if ($build.sha256 -ne $sum) { throw 'Pruefsummen von Build und Artefakt passen nicht zusammen' }

$port = 4456; $started = $false
$up = { py (Join-Path $c.vphoneApp 'vphoned.py') health *> $null; $LASTEXITCODE -eq 0 }
$ErrorActionPreference = 'Continue'
if (-not (& $up)) {
    Start-Process powershell -WindowStyle Minimized -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($c.vphoneApp)/vphone.ps1`"", '-VM', "`"$($c.phone)`""
    $started = $true
    for ($i = 0; $i -lt 60 -and -not (& $up); $i++) { Start-Sleep 5 }
}
$opts = @('--ipa', "$out/ipa/PureDarwinPhone.ipa", '--sha256', $sum, '--bundle-id', $build.bundle_id, '--app-dir', $c.vphoneApp, '--port', $port, '--out', $out)
if ($Guest) { $opts += '--guest', $c.guest }
py scripts/vphone_test.py @opts
$code = $LASTEXITCODE
if ($started -and -not $KeepPhone) { powershell -NoProfile -ExecutionPolicy Bypass -File "$($c.vphoneApp)/vphone.ps1" -Stop | Out-Null }
exit $code

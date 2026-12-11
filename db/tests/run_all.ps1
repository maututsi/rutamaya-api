# =====================================================================
#  RutaMaya · db/tests/run_all.ps1 — Corre las pruebas de los triggers
#
#  Requiere la BD levantada:   docker compose up -d --build db
#  Uso (desde ordinario/):     .\db\tests\run_all.ps1
#
#  Versión para PowerShell de run_all.sh: cada script se envía a psql
#  dentro del contenedor, precedido de _helpers.sql. Todos terminan en
#  ROLLBACK: no modifican la base.
# =====================================================================
$OutputEncoding           = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

$dir      = $PSScriptRoot
$compose  = Join-Path $dir '..\..\docker-compose.yml'
$helpers  = Get-Content (Join-Path $dir '_helpers.sql') -Raw -Encoding UTF8
$fallidos = @()

$scripts = Get-ChildItem $dir -Filter '*.sql' | Where-Object Name -match '^\d\d_' | Sort-Object Name
foreach ($f in $scripts) {
    Write-Host "`n=== $($f.Name) ==="
    $sql = $helpers + "`n" + (Get-Content $f.FullName -Raw -Encoding UTF8)
    $sql | docker compose -f $compose exec -T db sh -c 'psql -X -q -v ON_ERROR_STOP=1 -U $POSTGRES_USER -d $POSTGRES_DB'
    if ($LASTEXITCODE -ne 0) { $fallidos += $f.Name }
}

Write-Host ''
if ($fallidos.Count -eq 0) {
    Write-Host 'Todas las pruebas pasaron.'
} else {
    Write-Host "Pruebas con fallas: $($fallidos -join ', ')"
    exit 1
}

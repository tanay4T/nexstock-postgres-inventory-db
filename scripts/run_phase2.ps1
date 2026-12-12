# Windows PowerShell runner for Phase 2 build, 1M-row seed, tests, and data dictionary.
# Usage: .\scripts\run_phase2.ps1 [-Clean]

param(
    [switch]$Clean
)

$ErrorActionPreference = "Stop"

function Invoke-PsqlFile {
    param([string]$FilePath)
    Get-Content -Raw $FilePath | docker compose exec -T db psql -U nexstock -d nexstock -v ON_ERROR_STOP=1
    if ($LASTEXITCODE -ne 0) {
        throw "psql failed on $FilePath (exit code $LASTEXITCODE)"
    }
}

if ($Clean) {
    Write-Host "Resetting Docker containers and pgdata volume..." -ForegroundColor Yellow
    docker compose down -v
    if ($LASTEXITCODE -ne 0) { throw "docker compose down -v failed" }
}

Write-Host "Starting PostgreSQL & pgAdmin containers..." -ForegroundColor Cyan
docker compose up -d
if ($LASTEXITCODE -ne 0) { throw "docker compose up -d failed" }

Write-Host "Waiting for PostgreSQL readiness..." -ForegroundColor Cyan
for ($i = 0; $i -lt 30; $i++) {
    docker compose exec -T db pg_isready -U nexstock -d nexstock *> $null
    if ($LASTEXITCODE -eq 0) { break }
    Start-Sleep -Seconds 2
}
if ($LASTEXITCODE -ne 0) {
    throw "PostgreSQL did not become ready in time."
}

$schemaFiles = Get-ChildItem -Path "sql\01_schema\*.sql" | Sort-Object Name
foreach ($f in $schemaFiles) {
    Write-Host "Applying $($f.Name)..." -ForegroundColor Green
    Invoke-PsqlFile -FilePath $f.FullName
}

Write-Host "Running Day 4 negative constraint tests..." -ForegroundColor Cyan
Invoke-PsqlFile -FilePath "sql\tests\day04_negative_tests.sql"

Write-Host "Seeding ~1M rows via Python COPY..." -ForegroundColor Cyan
python python\seed_data.py
if ($LASTEXITCODE -ne 0) { throw "seed_data.py failed" }

$indexFiles = Get-ChildItem -Path "sql\02_constraints\*.sql" | Sort-Object Name
foreach ($f in $indexFiles) {
    Write-Host "Creating indexes from $($f.Name)..." -ForegroundColor Green
    Invoke-PsqlFile -FilePath $f.FullName
}

docker compose exec -T db psql -U nexstock -d nexstock -v ON_ERROR_STOP=1 -c "ANALYZE;"
if ($LASTEXITCODE -ne 0) { throw "ANALYZE failed" }

Write-Host "Running Day 8 sanity & ledger reconciliation checks..." -ForegroundColor Cyan
Invoke-PsqlFile -FilePath "sql\tests\sanity.sql"

Write-Host "Auto-generating docs/data_dictionary.md from PostgreSQL comments..." -ForegroundColor Cyan
python python\generate_data_dictionary.py
if ($LASTEXITCODE -ne 0) { throw "generate_data_dictionary.py failed" }

Write-Host "Phase 2 build, seed, and verification complete!" -ForegroundColor Green

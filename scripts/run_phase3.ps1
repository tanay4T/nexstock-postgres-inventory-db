# Windows PowerShell runner for full clean-room build + seed + Phase 3 automation + tests.
# Usage: .\scripts\run_phase3.ps1 [-Clean]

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

foreach ($dir in @("sql\01_schema")) {
    Get-ChildItem -Path "$dir\*.sql" | Sort-Object Name | ForEach-Object {
        Write-Host "Applying $($_.Name)..." -ForegroundColor Green
        Invoke-PsqlFile -FilePath $_.FullName
    }
}

Write-Host "Running Day 4 negative constraint tests..." -ForegroundColor Cyan
Invoke-PsqlFile -FilePath "sql\tests\day04_negative_tests.sql"

Write-Host "Seeding ~1M rows via Python COPY (before indexes & triggers)..." -ForegroundColor Cyan
python python\seed_data.py
if ($LASTEXITCODE -ne 0) { throw "seed_data.py failed" }

foreach ($dir in @("sql\02_constraints", "sql\08_indexes", "sql\05_views", "sql\03_functions", "sql\04_triggers")) {
    Get-ChildItem -Path "$dir\*.sql" | Sort-Object Name | ForEach-Object {
        Write-Host "Applying $($_.FullName)..." -ForegroundColor Green
        Invoke-PsqlFile -FilePath $_.FullName
    }
}

docker compose exec -T db psql -U nexstock -d nexstock -v ON_ERROR_STOP=1 -c "ANALYZE;"
if ($LASTEXITCODE -ne 0) { throw "ANALYZE failed" }

foreach ($testFile in @("sql\tests\day09_to_14_tests.sql", "sql\tests\e2e_flow.sql", "sql\tests\sanity.sql")) {
    Write-Host "Running $testFile..." -ForegroundColor Cyan
    Invoke-PsqlFile -FilePath $testFile
}

Write-Host "Auto-generating docs/data_dictionary.md..." -ForegroundColor Cyan
python python\generate_data_dictionary.py
if ($LASTEXITCODE -ne 0) { throw "generate_data_dictionary.py failed" }

Write-Host "Clean-room Phase 2 + Phase 3 build, seed, and tests PASSED!" -ForegroundColor Green

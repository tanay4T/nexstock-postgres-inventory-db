# Windows PowerShell clean-room runner for full Phase 1-5 build, 1M-row seed,
# ETL, DQ, SCD2, Star Schema, RBAC/RLS, and all test suites.
# Usage: .\scripts\run_phase5.ps1 [-Clean]

param(
    [switch]$Clean
)

$ErrorActionPreference = "Stop"

function Invoke-PsqlFile {
    param([string]$FilePath)
    Get-Content -Raw -Encoding UTF8 $FilePath | docker compose exec -T db psql -U nexstock -d nexstock -v ON_ERROR_STOP=1
    if ($LASTEXITCODE -ne 0) {
        throw "psql failed on $FilePath (exit code $LASTEXITCODE)"
    }
}

if ($Clean) {
    Write-Host "Cleaning any old containers/volumes..." -ForegroundColor Yellow
    $ErrorActionPreference = "Continue"
    docker compose -p nexstock-postgres-inventory-db down -v 2>&1 | Out-Null
    docker compose down -v 2>&1
    $rc = $LASTEXITCODE
    $ErrorActionPreference = "Stop"
    if ($rc -ne 0) { throw "docker compose down -v failed" }
}

Write-Host "Starting PostgreSQL 16 (WAL archiving enabled) & pgAdmin..." -ForegroundColor Cyan
$ErrorActionPreference = "Continue"
docker compose up -d 2>&1
$rc = $LASTEXITCODE
$ErrorActionPreference = "Stop"
if ($rc -ne 0) { throw "docker compose up -d failed" }

for ($i = 0; $i -lt 30; $i++) {
    docker compose exec -T db pg_isready -U nexstock -d nexstock *> $null
    if ($LASTEXITCODE -eq 0) { break }
    Start-Sleep -Seconds 2
}
if ($LASTEXITCODE -ne 0) { throw "PostgreSQL did not become ready in time." }

# Fix volume ownership for WAL archiving and backups
docker compose exec -u root -T db chown -R postgres:postgres /archive /backups
if ($LASTEXITCODE -ne 0) { throw "chown /archive /backups failed" }

# 1. Schema, constraints, functions (before seed)
foreach ($dir in @("sql\01_schema", "sql\02_constraints", "sql\03_functions")) {
    Get-ChildItem -Path "$dir\*.sql" | Sort-Object Name | ForEach-Object {
        Write-Host "Applying $($_.FullName)..." -ForegroundColor Green
        Invoke-PsqlFile -FilePath $_.FullName
    }
}

# 2. Seed ~1M rows
Write-Host "Seeding ~1M rows via Python COPY..." -ForegroundColor Cyan
python python\seed_data.py
if ($LASTEXITCODE -ne 0) { throw "seed_data.py failed" }

# 3. Triggers, views, secondary indexes, ETL, DQ/SCD2, star schema, security (LAST)
foreach ($dir in @("sql\04_triggers", "sql\05_views", "sql\08_indexes", "sql\09_etl", "sql\10_quality", "sql\07_analytics")) {
    Get-ChildItem -Path "$dir\*.sql" | Sort-Object Name | ForEach-Object {
        Write-Host "Applying $($_.FullName)..." -ForegroundColor Green
        Invoke-PsqlFile -FilePath $_.FullName
    }
}

Write-Host "Applying RBAC, RLS & masking (last)..." -ForegroundColor Cyan
python python\apply_security.py
if ($LASTEXITCODE -ne 0) { throw "apply_security.py failed" }

docker compose exec -T db psql -U nexstock -d nexstock -v ON_ERROR_STOP=1 -c "VACUUM ANALYZE;"
if ($LASTEXITCODE -ne 0) { throw "VACUUM ANALYZE failed" }

# 4. Generate dirty CSV & run DQ
python python\make_dirty_data.py
if ($LASTEXITCODE -ne 0) { throw "make_dirty_data.py failed" }

python python\etl.py dq
if ($LASTEXITCODE -ne 0) { throw "etl.py dq failed" }

# 5. Run all SQL, Python, and pytest suites
foreach ($testFile in @(
    "sql\tests\day04_negative_tests.sql",
    "sql\tests\day09_to_14_tests.sql",
    "sql\tests\e2e_flow.sql",
    "sql\tests\day24_security_tests.sql",
    "sql\tests\day25_star_reconciliation.sql",
    "sql\tests\sanity.sql"
)) {
    Write-Host "Running $testFile..." -ForegroundColor Cyan
    Invoke-PsqlFile -FilePath $testFile
}

python python\concurrency_demos.py
if ($LASTEXITCODE -ne 0) { throw "concurrency_demos.py failed" }

python -m pytest python\tests\test_etl.py -v
if ($LASTEXITCODE -ne 0) { throw "pytest test_etl.py failed" }

python python\injection_demo.py
if ($LASTEXITCODE -ne 0) { throw "injection_demo.py failed" }

python python\generate_data_dictionary.py
if ($LASTEXITCODE -ne 0) { throw "generate_data_dictionary.py failed" }

Write-Host "Clean-room Phase 1-5 build, seed, ETL, DQ, security, star schema, and tests PASSED!" -ForegroundColor Green

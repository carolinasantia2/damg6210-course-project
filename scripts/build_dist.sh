#!/usr/bin/env bash
# ---------- Build dist/ (P5-11: final assembly) ----------
# Assembles the five graded scripts from the source files, in dependency
# order:
#   dist/create_tables.sql      <- CREATE DATABASE + every DROP + every CREATE TABLE
#   dist/insert_script.sql      <- every INSERT
#   dist/encryption_script.sql  <- column-level encryption
#   dist/indexes_script.sql     <- every non-clustered index
#   dist/psm_script.sql         <- functions -> views -> procedures -> triggers
#
# Run order of the five scripts:
#   create_tables -> insert_script -> encryption_script -> indexes_script -> psm_script
#
# Run from the repo root (macOS Terminal, Linux, or Git Bash on Windows):
#   bash scripts/build_dist.sh
#
# dist/ is generated output. Never edit it by hand: fix the source file
# under src/ or scripts/, then rerun this script.
set -euo pipefail

DB_NAME="AppointmentBookingDB"
RUN_ORDER="create_tables -> insert_script -> encryption_script -> indexes_script -> psm_script"

# Explicit create order, parents first. NOT alphabetical: CancellationPolicy
# must follow Location, and Service must follow ServiceCategory.
TABLES=(
  "01_foundation/dbo.Business.sql"
  "01_foundation/dbo.Location.sql"
  "01_foundation/dbo.CancellationPolicy.sql"
  "01_foundation/dbo.LocationSocialMedia.sql"
  "01_foundation/dbo.ServiceCategory.sql"
  "01_foundation/dbo.Service.sql"
  "02_booking_core/dbo.Customer.sql"
  "02_booking_core/dbo.Appointment.sql"
  "02_booking_core/dbo.PaymentMethod.sql"
  "03_staff_time/dbo.Staff.sql"
  "03_staff_time/dbo.StaffService.sql"
  "03_staff_time/dbo.StaffAvailability.sql"
  "03_staff_time/dbo.TimeSlot.sql"
  "04_outcomes/dbo.Payment.sql"
  "04_outcomes/dbo.Cancellation.sql"
  "04_outcomes/dbo.Notification.sql"
  "05_appointment_service/dbo.AppointmentService.sql"
  "06_audit/dbo.AppointmentServiceAudit.sql"
)

SEEDS=(
  "01_foundation_data.sql"
  "02_booking_core_data.sql"
  "03_staff_time_data.sql"
  "04_outcomes_data.sql"
  "05_appointment_service_data.sql"
)

DROP_SCRIPT="scripts/pre-deployment/drop_all_tables.sql"
ENCRYPTION_SRC="src/Security/encrypt_PaymentMethod_LastFourDigits.sql"

CREATE_OUT="dist/create_tables.sql"
INSERT_OUT="dist/insert_script.sql"
ENCRYPTION_OUT="dist/encryption_script.sql"
INDEXES_OUT="dist/indexes_script.sql"
PSM_OUT="dist/psm_script.sql"

missing=0

# Fail early if any fixed source file is missing.
for f in "$DROP_SCRIPT" "$ENCRYPTION_SRC" "${TABLES[@]/#/src/Tables/}" "${SEEDS[@]/#/scripts/post-deployment/}"; do
  if [[ ! -f "$f" ]]; then echo "Missing: $f" >&2; missing=1; fi
done

# Folder-based objects are picked up automatically: a new index, function,
# view, procedure, or trigger only needs its own .sql file in the right
# folder. Within a folder, files don't depend on each other, so they're
# sorted by name for a stable build. Each folder must hold at least the
# number of objects the assignment requires, and no file may be empty.
collect() {   # collect <folder> <minimum> -> fills the array FOUND
  local dir="$1" min="$2"
  shopt -s nullglob
  FOUND=("$dir"/*.sql)
  shopt -u nullglob
  if [[ ${#FOUND[@]} -lt $min ]]; then
    echo "Too few files: $dir/ has ${#FOUND[@]}, needs at least $min" >&2; missing=1
  fi
  local f
  for f in "${FOUND[@]}"; do
    if [[ ! -s "$f" ]]; then echo "Empty file: $f" >&2; missing=1; fi
  done
}

collect "src/Indexes" 3;                          INDEX_FILES=("${FOUND[@]}")
collect "src/Programmability/Functions" 3;        FUNCTION_FILES=("${FOUND[@]}")
collect "src/Programmability/Views" 3;            VIEW_FILES=("${FOUND[@]}")
collect "src/Programmability/StoredProcedures" 3; PROCEDURE_FILES=("${FOUND[@]}")
collect "src/Programmability/Triggers" 1;         TRIGGER_FILES=("${FOUND[@]}")

[[ $missing -eq 0 ]] || { echo "Build stopped. Nothing was written." >&2; exit 1; }

# Print a source file with its UTF-8 byte-order mark stripped (some editors
# save one, and a BOM in the middle of a combined file breaks parsing),
# followed by a newline so files never run together. The $'...' quoting
# and LC_ALL=C make this work with both macOS (BSD) sed and GNU sed.
emit() {
  echo
  echo "-- =================================================================="
  echo "-- Source: $1"
  echo "-- =================================================================="
  LC_ALL=C sed $'1s/^\xEF\xBB\xBF//' "$1"
  echo
}

# For psm_script.sql: CREATE VIEW / PROCEDURE / FUNCTION / TRIGGER must be
# the first statement in its batch, so a source file that forgets its final
# GO would break the next object. An extra GO after each file guarantees a
# batch break; when the file already ends in GO, the extra one is harmless.
emit_batch() {
  emit "$1"
  echo "GO"
}

# The same header goes at the top of every output file: what it is, that
# it's generated, the run order, and a USE so it always runs against the
# project database. header <file name> <description line>...
header() {
  local name="$1"; shift
  echo "-- ---------- $name ----------"
  echo "-- GENERATED by scripts/build_dist.sh. Do not edit by hand."
  local line
  for line in "$@"; do echo "-- $line"; done
  echo "--"
  echo "-- Run order: $RUN_ORDER"
  echo
}

use_db() {
  echo "USE $DB_NAME;"
  echo "GO"
}

mkdir -p dist
# Remove earlier outputs, including the old P4 file names, so dist/ only
# ever holds the five current scripts.
rm -f dist/*.sql

{
  header "create_tables.sql" \
    "Creates the database if needed, drops every table (children first)," \
    "then creates all ${#TABLES[@]} tables in dependency order. Safe to rerun."
  # This one script switches to master first, because the database may not
  # exist yet; the others start straight with USE.
  echo "USE master;"
  echo "GO"
  echo
  echo "IF DB_ID(N'$DB_NAME') IS NULL"
  echo "    CREATE DATABASE $DB_NAME;"
  echo "GO"
  echo
  use_db
  emit "$DROP_SCRIPT"
  for t in "${TABLES[@]}"; do emit "src/Tables/$t"; done
} > "$CREATE_OUT"

{
  header "insert_script.sql" \
    "Seeds every table in dependency order. Hardcoded FK values assume" \
    "freshly created tables, so run create_tables.sql first."
  use_db
  echo
  echo "-- Guard: refuse to run against tables that already hold data, since"
  echo "-- the hardcoded FK values would point at the wrong rows. SET NOEXEC ON"
  echo "-- skips every remaining batch; it's switched back off at the end."
  echo "IF EXISTS (SELECT 1 FROM dbo.Business)"
  echo "BEGIN"
  echo "    RAISERROR('Tables already contain data. Run create_tables.sql first, then rerun this script.', 16, 1);"
  echo "    SET NOEXEC ON;"
  echo "END"
  echo "GO"
  for s in "${SEEDS[@]}"; do emit "scripts/post-deployment/$s"; done
  echo "SET NOEXEC OFF;"
  echo "GO"
} > "$INSERT_OUT"

{
  header "encryption_script.sql" \
    "Encrypts PaymentMethod.LastFourDigits with a symmetric key. Runs after" \
    "insert_script.sql because it encrypts rows that already exist. Safe to rerun."
  use_db
  emit "$ENCRYPTION_SRC"
} > "$ENCRYPTION_OUT"

{
  header "indexes_script.sql" \
    "Every non-clustered index, one source file each from src/Indexes/." \
    "Each drops its index if it exists first, so this is safe to rerun."
  use_db
  for f in "${INDEX_FILES[@]}"; do emit "$f"; done
} > "$INDEXES_OUT"

{
  header "psm_script.sql" \
    "Every function, view, stored procedure, and trigger, from src/Programmability/." \
    "Order matters: functions first (views and procedures call them), then" \
    "views, procedures, and triggers. Everything uses CREATE OR ALTER, so" \
    "this is safe to rerun."
  use_db
  echo
  echo "-- ========================== FUNCTIONS =============================="
  for f in "${FUNCTION_FILES[@]}"; do emit_batch "$f"; done
  echo "-- ============================ VIEWS ================================"
  for f in "${VIEW_FILES[@]}"; do emit_batch "$f"; done
  echo "-- ===================== STORED PROCEDURES ==========================="
  for f in "${PROCEDURE_FILES[@]}"; do emit_batch "$f"; done
  echo "-- =========================== TRIGGERS =============================="
  for f in "${TRIGGER_FILES[@]}"; do emit_batch "$f"; done
} > "$PSM_OUT"

count() { grep -ciE "$1" "$2" || true; }

echo "Built $CREATE_OUT ($(count '^CREATE TABLE' "$CREATE_OUT") tables)"
echo "Built $INSERT_OUT ($(count '^INSERT INTO' "$INSERT_OUT") INSERT statements)"
echo "Built $ENCRYPTION_OUT"
echo "Built $INDEXES_OUT ($(count '^CREATE NONCLUSTERED INDEX' "$INDEXES_OUT") indexes)"
echo "Built $PSM_OUT ($(count '^CREATE OR ALTER FUNCTION' "$PSM_OUT") functions," \
     "$(count '^CREATE OR ALTER VIEW' "$PSM_OUT") views," \
     "$(count '^CREATE OR ALTER PROCEDURE' "$PSM_OUT") procedures," \
     "$(count '^CREATE OR ALTER TRIGGER' "$PSM_OUT") triggers)"
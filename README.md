# Appointment Booking Database

SQL Server implementation of our appointment booking system: 18 tables with their constraints and seed data (P4), plus stored procedures, functions, views, a trigger, indexes, column encryption, and a Tableau dashboard (P5). The design this is built from (ERD and design document) is in `docs/`.

**Status:** P5 complete. The five graded scripts are built and committed in `dist/`.
Tasks, owners, and dates live in the **Appointment Booking System** GitHub project. Each task's description lists its steps and its "Done when" checklist.

---

## 1. Repo structure

```
appointment-booking-db/
├── src/
│   ├── Tables/                          <- one CREATE TABLE file per table
│   │   ├── 01_foundation/
│   │   ├── 02_booking_core/
│   │   ├── 03_staff_time/
│   │   ├── 04_outcomes/
│   │   ├── 05_appointment_service/
│   │   └── 06_audit/                    (P5: audit table for the trigger)
│   ├── Programmability/                 (P5)
│   │   ├── Functions/                   <- fn_ files
│   │   ├── Views/                       <- vw_ files
│   │   ├── StoredProcedures/            <- usp_ files
│   │   └── Triggers/                    <- trg_ files
│   ├── Indexes/                         (P5) <- IX_ files
│   └── Security/                        (P5) <- column encryption
├── scripts/
│   ├── build_dist.sh                    <- assembles dist/ from src/ and scripts/
│   ├── pre-deployment/
│   │   └── drop_all_tables.sql          <- drops every table, children first
│   └── post-deployment/                 <- seed data (INSERTs), one file per cluster
├── tests/                               <- checks you run after building (see section 3)
├── dist/                                <- THE GRADED FILES (see below). Don't edit.
├── docs/
│   └── visualization/                   (P5) <- Tableau workbook, report PDF, data
├── gui/                                 (P5, bonus)
└── README.md
```

### What goes in each folder

**`src/Tables/<cluster>/`**: table definitions only. Each file is named `dbo.<TableName>.sql` and holds one `CREATE TABLE` statement with its PK, identity column, data types, nullability, FKs, and any CHECK or UNIQUE constraints. No INSERTs and no DROPs belong here.

**`src/Programmability/`**: one function, view, procedure, or trigger per file, named after the object (e.g. `dbo.fn_AppointmentTotal.sql`). See the P5 conventions in section 4.

**`src/Indexes/`**: one non-clustered index per file, named after the index.

**`src/Security/`**: the column encryption script (keys, certificate, and encrypting `PaymentMethod.LastFourDigits`).

**`scripts/pre-deployment/`**: scripts that run *before* the tables are created. Right now this is just `drop_all_tables.sql`, which lists all 18 tables.

**`scripts/post-deployment/`**: seed data that runs *after* the tables exist. Each cluster has one file named `0X_<cluster>_data.sql` with at least 10 rows per table.

**`tests/`**: queries that check the database after a build. Every row they return should show `OK`. Section 3 lists each one and the order to run them in.

**`docs/`**: reference material: the ERD, the design document, and the visualization files.

### ⚠️ `dist/`: the files we submit

`dist/` holds the five graded deliverables. They're **generated, not written by hand**: `scripts/build_dist.sh` assembles them from `src/` and `scripts/` in the correct order, and adds the same header to each one (what it contains, the run order, and `USE AppointmentBookingDB;`).

| File | Contains |
|---|---|
| `create_tables.sql` | `CREATE DATABASE` (if needed), every `DROP TABLE IF EXISTS`, all 18 `CREATE TABLE` statements |
| `insert_script.sql` | every `INSERT`, in dependency order, with a guard that refuses to run against tables that already hold data |
| `encryption_script.sql` | master key, certificate, AES-256 symmetric key, and encryption of `PaymentMethod.LastFourDigits` |
| `indexes_script.sql` | every non-clustered index |
| `psm_script.sql` | functions → views → procedures → triggers |

- **Never edit anything in `dist/` directly.** If something is wrong, fix the original file under `src/` or `scripts/`, rebuild, and commit the rebuilt `dist/` files together with the fix.
- The build stops without writing anything if a source file is missing or empty, or if a folder has fewer objects than the assignment requires (3 functions, 3 views, 3 procedures, 3 indexes, 1 trigger).

To rebuild, run this from the repo root in Terminal:

```bash
bash scripts/build_dist.sh
```

---

## 2. Execution order (this is what breaks builds)

A table can only be created after every table it references exists, and it can only be dropped after every table that references it is gone. Running files in the wrong order fails with an FK error.

### ⚠️ Don't run files in folder (alphabetical) order

Alphabetical order is wrong even inside a single folder. `dbo.CancellationPolicy.sql` sorts before `dbo.Location.sql`, but CancellationPolicy references Location. `dbo.Service.sql` sorts before `dbo.ServiceCategory.sql`, but Service references ServiceCategory. The build script uses the explicit order below, so running the `dist/` files avoids this entirely.

### Table create order (parents first)

| # | Cluster | Tables, in this exact order |
|---|---|---|
| 01 | Foundation | Business → Location → CancellationPolicy → LocationSocialMedia → ServiceCategory → Service |
| 02 | Booking core | Customer → Appointment → PaymentMethod |
| 03 | Staff & time | Staff → StaffService → StaffAvailability → TimeSlot |
| 04 | Outcomes | Payment → Cancellation → Notification |
| 05 | Appointment service | AppointmentService |
| 06 | Audit | AppointmentServiceAudit |

Seed data runs in the same order: `01_foundation_data.sql` through `05_appointment_service_data.sql`. The audit table has no seed data. It fills up as statuses change.

### Drop order (children first)

Dropping is the exact reverse. `scripts/pre-deployment/drop_all_tables.sql` handles it, using `DROP TABLE IF EXISTS` so it runs cleanly even when some tables haven't been created yet.

### Submission script run order

```
create_tables.sql → insert_script.sql → encryption_script.sql → indexes_script.sql → psm_script.sql
```

- **Encryption runs after the inserts** because it encrypts rows that already exist.
- **PSM runs last** because its objects reference the final table shapes. Inside it, functions come first, since views and procedures call them.

---

## 3. Testing on your local database

We're all on Macs, so SQL Server runs in Docker, and we connect with the VS Code MSSQL extension (or `sqlcmd`, installed with `brew install sqlcmd`).

### A full clean run

1. **Pull the latest `main`** (see the git workflow below).
2. **Rebuild** (optional, since `dist/` is committed): `bash scripts/build_dist.sh`. It should report 18 tables, 20 INSERT statements, 4 indexes, and 3 functions / 4 views / 3 procedures / 1 trigger.
3. **Run the five scripts in order**: `dist/create_tables.sql` → `insert_script.sql` → `encryption_script.sql` → `indexes_script.sql` → `psm_script.sql`. `create_tables.sql` creates the database if needed and resets every table, so you can start from any state.
4. **Run the tests in the order below.** Every row should show `OK`.

### The tests

| Order | Test | Checks | Run |
|---|---|---|---|
| 1 | `check_tables.sql` | lists the 18 tables | any time |
| 1 | `01`–`05_*_data_rows.sql` | row counts, schema objects, cross-table rules for each cluster | any time on fresh data |
| 1 | `07_reporting_views.sql` | views vs. base tables (section 1), exact seed values (section 2) | before 06, 08, 09 |
| 1 | `10_audit_trigger.sql` | trigger logs single, multi-row, and mixed updates | any time (rolled back) |
| 1 | `11_psm_objects.sql` | every P5 requirement: procedures, functions, views, trigger, indexes, encryption | any time |
| 2 | `06_book_appointment_data_rows.sql` | booking rules, rollback, one valid booking (slots 27–28) | **once per clean run** |
| 2 | `08_usp_CancelAppointment.sql` | fee rule, cancellation rules, refunds (slots 33, 35) | **once per clean run** |
| 2 | `09_usp_CompleteAppointment.sql` | completion rules, remaining-balance charge (slots 30–31, 36–40) | **once per clean run** |

Group 2 tests make real bookings, so they change the row counts that group 1 checks, and a second run fails because their slots are already taken. If a group 2 test shows "Time slot is already booked," it isn't a bug: rerun the five scripts and run it again.

### Common editor messages that aren't errors

- **"Invalid object name" in the Problems tab:** the VS Code extension's IntelliSense cache is out of date. Run **MS SQL: Refresh IntelliSense Cache** from the command palette (Cmd+Shift+P). The **Messages** tab of the query results is what shows real errors.
- **"There is already an object named..." on a file in `/var/folders/...`:** that's a temporary file the extension creates when you open an object's definition. Close it without saving or running it.

### Why you should always rebuild from scratch

The seed files use hardcoded FK values (for example `LocationID = 3`). This assumes every table was just created, so its identity column starts at 1. If you run a seed file twice, or run it after deleting rows, the IDs shift and the FK values point at the wrong rows. `insert_script.sql` refuses to run against tables that already hold data for this reason.

---

## 4. Conventions

### Tables (P4)

- **Dialect:** SQL Server (T-SQL) only.
- **Primary keys:** `<Entity>ID INT IDENTITY(1,1) NOT NULL`, for example `StaffID`.
- **Foreign keys:** use the same name as the referenced PK, for example `Staff.LocationID`.
- **Data types:** match the ERD in `docs/`.
- **Name every constraint**, so an error message tells you which rule failed:
  - `PK_<Table>`, e.g. `PK_Staff`
  - `FK_<ChildTable>_<ParentTable>`, e.g. `FK_Staff_Location`
  - `UQ_<Table>_<Column>`, e.g. `UQ_CancellationPolicy_LocationID`
  - `CK_<Table>_<Column>`, e.g. `CK_Service_Price`
  - `DF_<Table>_<Column>`, e.g. `DF_Customer_RegistrationDate`
- **End each statement with `GO`** so each file runs as its own batch.
- **Seed data:** at least 10 rows per table, in dependency order within your file. Escape apostrophes by doubling them (`'Men''s Haircut'`).

### Programmability, indexes, and security (P5)

- **Naming prefixes:** `fn_` functions, `vw_` views, `usp_` procedures, `trg_` triggers, `IX_<Table>_<Column>` indexes. **Never use `sp_` for procedures**: SQL Server reserves it for system procedures and looks in `master` first.
- **One object per file**, named after the object, e.g. `dbo.usp_BookAppointment.sql`, with a header comment saying what it does and what uses it.
- **Rerunnable:** every function, view, procedure, and trigger uses `CREATE OR ALTER`. Every index file starts with `DROP INDEX IF EXISTS`.
- **No `WITH SCHEMABINDING`.** A schema-bound view or function stops `create_tables.sql` from dropping its tables on a rerun.
- **Procedures** follow the structure of `usp_BookAppointment`: `SET NOCOUNT ON; SET XACT_ABORT ON;`, then `BEGIN TRY` / `BEGIN TRAN` / `COMMIT`, and in `BEGIN CATCH`: `IF @@TRANCOUNT > 0 ROLLBACK;` followed by `THROW;`.
- **Views:** no `ORDER BY` inside a view. Sort when you query it.
- **Triggers** must handle multi-row changes: join `inserted` and `deleted`, never copy a single value into a variable.

### ⚠️ Encrypted column

`PaymentMethod.LastFourDigits` is encrypted by `encryption_script.sql`. After it runs, the column holds encrypted bytes, not digits. **Don't reference it in any view, function, procedure, or index.** Only the encryption script and its decrypt demo use it.

### Visualization

We're using **Tableau Desktop** (Power BI Desktop is Windows-only, and we're all on Macs). The dashboard is built from the reporting views, exported to CSV, and saved as a packaged workbook (`.twbx`) that bundles the data. Everything is in `docs/visualization/`.

---

## 5. What P5 delivers

| Requirement | Objects |
|---|---|
| 3+ stored procedures (input/output parameters, transactions, TRY...CATCH) | `usp_BookAppointment`, `usp_CancelAppointment`, `usp_CompleteAppointment` |
| 3+ views | `vw_AppointmentDetails`, `vw_RevenueByLocation`, `vw_CancellationSummary`, `vw_StaffUtilization` |
| 3+ user-defined functions | `fn_AppointmentTotal`, `fn_CustomerFullName`, `fn_CalculateCancellationFee` |
| 1+ DML trigger | `trg_AppointmentService_StatusAudit` (logs status changes to `AppointmentServiceAudit`) |
| Column encryption | `PaymentMethod.LastFourDigits`, AES-256 symmetric key protected by a certificate |
| 3+ non-clustered indexes | `IX_AppointmentService_AppointmentID`, `IX_Appointment_CustomerID`, `IX_Payment_AppointmentID`, `IX_Staff_LocationID` |
| Data visualization | Tableau dashboard and `visualization_report.pdf` in `docs/visualization/` |
| GUI for CRUD (bonus) | `gui/` |

`tests/11_psm_objects.sql` confirms every row of this table in one run.

---

## 6. Team git workflow: how to work safely on our project

To keep our main code safe, you cannot push changes directly to the `main` branch. Instead, follow these 4 steps to do your work.

### Step 1: Get the latest code

```bash
git checkout main && git pull
```

### Step 2: Create your own work branch

Never work directly on `main`. Create a personal branch named after what you are building.

```bash
git checkout -b feature/your-name-task-name
```

Example: `git checkout -b feature/sam-reporting-views`

### Step 3: Save and upload your work

```bash
git add .
git commit -m "Briefly describe what you changed"
git push origin feature/your-name-task-name
```

Before you commit, run `git status` to check that you're only adding files for your task.

### Step 4: Ask for review (pull request)

1. Go to our project page on GitHub.com.
2. Click the yellow **"Compare & pull request"** banner.
3. Describe what you did, and paste the results of the task's "Done when" checks.
4. Submit it.

Before opening the PR, do a full clean run (section 3) and confirm everything runs with no errors. Once it's approved, it will be merged into `main`.

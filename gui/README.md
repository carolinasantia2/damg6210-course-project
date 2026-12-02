# Appointment Booking GUI (P5-10, bonus)

A small web app, built with [Streamlit](https://streamlit.io), on top of `AppointmentBookingDB`. It runs on your own computer in your browser, and connects to the **same SQL Server in Docker that you already use in VS Code**.

| Page | What you can do | Database objects it uses |
|---|---|---|
| **Customers** | List, add, edit, and delete customers | `dbo.Customer` |
| **Appointments** | See every booked service, filtered by status | `vw_AppointmentDetails` |
| | **Book** a service, an optional add-on, and an optional deposit (shows the new AppointmentID) | `usp_BookAppointment` |
| | **Cancel** an upcoming appointment (shows the fee and refund) | `usp_CancelAppointment` → `fn_CalculateCancellationFee` |
| | **Complete** an appointment (shows the amount charged) | `usp_CompleteAppointment` → `fn_AppointmentTotal` |
| | **Status history**: every status change on an appointment's services | `AppointmentServiceAudit`, filled by `trg_AppointmentService_StatusAudit` |

---

## Contents

- [Before you start](#before-you-start)
- [Setup on macOS](#setup-on-macos)
- [Setup on Windows](#setup-on-windows)
- [Check that it works](#check-that-it-works)
- [Using the app](#using-the-app)
- [Demo screenshots](#demo-screenshots)
- [What's been tested](#whats-been-tested)
- [Troubleshooting](#troubleshooting)

---

## Before you start

You need these on either system:

| | How to check |
|---|---|
| **SQL Server running in Docker**, the same container you use with VS Code | Docker Desktop shows the container as running, or `docker ps` lists it |
| **Your SQL Server login**: server/port, username (usually `sa`), and password | It's what you enter when connecting in the VS Code MSSQL extension |
| **The database built from the five `dist/` scripts** | See step 1 below |

### Step 1 (both systems): build the database

Follow **"How to test"** in PR #48 (also section 3 of the main README). In VS Code, connected to your Docker SQL Server, run the five scripts in `dist/` **in this order**, each with no errors:

```
create_tables.sql → insert_script.sql → encryption_script.sql → indexes_script.sql → psm_script.sql
```

> ⚠️ **The GUI makes real bookings**, just like the group 2 tests (`06`, `08`, `09`). Anything you book, cancel, or complete in the GUI changes the row counts the group 1 tests check, and takes slots the group 2 tests use. **Before running the tests after using the GUI, rerun the five scripts** to get a fresh database.

Then follow the setup for your system. Steps 2–4 are one-time setup; step 5 is how you start the app every time.

---

## Setup on macOS

Run these commands in **Terminal** (or the VS Code terminal).

### Step 2 (macOS): install Homebrew and the SQL Server ODBC driver (once)

The VS Code MSSQL extension has its own built-in driver, but Python needs one installed on your Mac.

1. If you don't have Homebrew (`brew --version` says "command not found"), install it from [brew.sh](https://brew.sh) and follow the "Next steps" it prints at the end.
2. Install Microsoft's driver (Homebrew installs `unixodbc` with it):

   ```bash
   brew tap microsoft/mssql-release https://github.com/Microsoft/homebrew-mssql-release
   brew update
   HOMEBREW_ACCEPT_EULA=Y brew install msodbcsql18
   ```

3. Check that it's installed:

   ```bash
   odbcinst -q -d
   ```

   The output should include `[ODBC Driver 18 for SQL Server]`.

### Step 3 (macOS): set up Python (once)

1. Check your Python version. You need **3.11 or newer**:

   ```bash
   python3 --version
   ```

   If it's older, or "command not found", install a newer one with `brew install python@3.12`, then use `python3.12` instead of `python3` in the next command.

2. From the repo root, create a virtual environment inside `gui/` and install the packages into it:

   ```bash
   cd gui
   python3 -m venv .venv
   source .venv/bin/activate
   pip install -r requirements.txt
   ```

   When the environment is active, your prompt starts with `(.venv)`. The packages go into `gui/.venv/` only, which is git-ignored.

### Step 4 (macOS): point the app at your database (once)

1. Still in the `gui` folder, copy the example settings file:

   ```bash
   cp .streamlit/secrets.example.toml .streamlit/secrets.toml
   ```

2. Open the copy. `.streamlit` is a hidden folder, so Finder won't show it; open it from VS Code instead, or run:

   ```bash
   open -e .streamlit/secrets.toml
   ```

3. Fill in your own values (see [Filling in secrets.toml](#filling-in-secretstoml) below). On macOS, keep `driver = "ODBC Driver 18 for SQL Server"`.

### Step 5 (macOS): start the app

Make sure Docker Desktop is running with your SQL Server container. Then, from the `gui` folder:

```bash
source .venv/bin/activate
streamlit run app.py
```

Your browser opens http://localhost:8501. **The first time only**, Streamlit asks for an email address in the terminal: it's optional, so press **Enter** to skip.

**To stop the app:** press **Ctrl+C** in that terminal, then close the browser tab.

Next time, you only need step 5. In a new terminal, `cd` into `gui` first.

---

## Setup on Windows

Run these commands in **PowerShell** (or the VS Code terminal).

### Step 2 (Windows): the ODBC driver

**Nothing to install.** Windows comes with a driver called `SQL Server`, and the app works with it. If you've installed Microsoft's "ODBC Driver 18 for SQL Server", that works too.

### Step 3 (Windows): set up Python (once)

1. Check your Python version. You need **3.11 or newer**:

   ```powershell
   python --version
   ```

   If it's older, or not found, install Python from [python.org](https://www.python.org/downloads/) and tick **"Add python.exe to PATH"** in the installer.

2. From the repo root, create a virtual environment inside `gui\` and install the packages into it:

   ```powershell
   cd gui
   python -m venv .venv
   .venv\Scripts\python -m pip install -r requirements.txt
   ```

   The packages go into `gui\.venv\` only, which is git-ignored.

   > ⚠️ **Keep the repo in a short folder path**, e.g. `C:\Users\<you>\Documents\damg6210-course-project` (under about 80 characters). Some files inside the packages are nested very deep, and Windows refuses paths longer than 260 characters by default, so `pip install` fails with "No such file or directory … Long Path support" when the repo sits in a deep folder. See [Troubleshooting](#troubleshooting) if that happens.

### Step 4 (Windows): point the app at your database (once)

1. Still in the `gui` folder, copy the example settings file:

   ```powershell
   copy .streamlit\secrets.example.toml .streamlit\secrets.toml
   ```

2. Open the copy in VS Code (`.streamlit` is a hidden folder, so File Explorer may not show it).
3. Fill in your own values (see [Filling in secrets.toml](#filling-in-secretstoml) below). On Windows, change the driver line to:

   ```toml
   driver = "SQL Server"
   ```

   (or keep `"ODBC Driver 18 for SQL Server"` if you have it installed).

### Step 5 (Windows): start the app

Make sure Docker Desktop is running with your SQL Server container. Then, from the `gui` folder:

```powershell
.venv\Scripts\streamlit run app.py
```

Your browser opens http://localhost:8501. **The first time only**, Streamlit asks for an email address in the terminal: it's optional, so press **Enter** to skip.

**To stop the app:** press **Ctrl+C** in that terminal, then close the browser tab.

Next time, you only need step 5. In a new terminal, `cd` into `gui` first.

---

## Filling in secrets.toml

`gui/.streamlit/secrets.toml` holds your connection settings. Use the **same server, login, and password you use in the VS Code MSSQL extension**:

```toml
[database]
driver = "ODBC Driver 18 for SQL Server"   # macOS. On Windows: "SQL Server"
server = "localhost,1433"                  # localhost,<port your container publishes>
database = "AppointmentBookingDB"
username = "sa"
password = "YOUR_PASSWORD_HERE"            # replace with your own password
trust_server_certificate = true            # the Docker image uses a self-signed certificate
```

- **`server`:** write it as `localhost,<port>`, with a comma, not a colon. To find the port, run `docker ps`: the `PORTS` column shows something like `0.0.0.0:1433->1433/tcp`, and the **first** number is your port.
- **`password`:** the password you set for `sa` when you created the container (`MSSQL_SA_PASSWORD`), the same one VS Code uses.
- **Keep the quotation marks** around each text value.

`secrets.toml` is listed in `gui/.gitignore`, so git never commits it. **Never commit it or paste your password in the team chat.** Everyone fills in their own copy.

---

## Check that it works

After step 5, in the browser:

1. The **Customers** page shows a table of **12 customers** (Emily Chen, Marcus Johnson, …). That means the app is connected.
2. Click **Appointments** in the left sidebar. You see the seeded appointments and four options: **Book**, **Cancel**, **Complete**, **Status history**.
3. Under **Book**, the **Time slot** dropdown lists 2027 slots. That means the future slots from P5-06 are there.

If you see a red message instead, look it up in [Troubleshooting](#troubleshooting).

---

## Using the app

- **Every write with business rules goes through a stored procedure**, so the rules and transactions stay in the database. The app never re-implements them.
- **The dropdowns only offer choices that should work** (open future slots, the customer's own cards, appointments that can still be cancelled or completed), but the procedures still check every rule. To see a procedure refuse a call:
  - **Book:** turn on **Show taken slots too**, pick a slot marked `TAKEN`, and book it.
  - **Cancel / Complete:** turn on **Show every appointment** and pick one that's already cancelled or completed.
- **Errors appear as readable messages, not crashes**: the procedures' own messages (e.g. "Time slot is already booked."), plus plain-English versions of the Customer CHECK constraints, the unique email index, and the foreign key that blocks deleting a customer who has appointments.
- **After a cancel or complete**, the message says how many status changes the audit trigger logged. **Status history** lists them.
- **Cards are shown as type and expiry**, e.g. `Visa · exp 2028-08 (card #1)`. The app never reads `PaymentMethod.LastFourDigits`, which is encrypted (section 4 of the main README).

---

## Demo screenshots

All in `gui/screenshots/`:

| # | Operation |
|---|---|
| 01 | Customers: read (list) |
| 02 | Customers: create |
| 03 | Customers: update |
| 04 | Customers: delete |
| 05 | Error: deleting a customer who has appointments (FK) |
| 06 | Book: the form (core service + add-on + deposit) |
| 07 | Book: success, new AppointmentID shown |
| 08 | Error: booking a slot that's already taken |
| 09 | Complete: amount charged (total minus deposit) and audit rows logged |
| 10 | Error: completing an appointment that's already completed |
| 11 | Cancel: fee, refund, and audit row logged |
| 12 | Status history: the trigger's audit rows |

---

## What's been tested

On a fresh database built from the five `dist/` scripts (18 tables):

- **The team's tests**, in the "How to test" order: `check_tables`, `01`–`05`, `07`, `10`, `11`, then `06`, `08`, `09` once each. Every row OK.
- **Every GUI operation, including the error cases**, through Streamlit's `AppTest` (31 checks, all passing) and by hand in the browser (see the screenshots).
- **Bad settings** (no `secrets.toml`, a missing setting, a driver that isn't installed, nothing listening on the port): each shows a readable message instead of crashing.
- **Windows**, with the built-in `SQL Server` driver.

**Not yet tested: macOS.** The steps above follow Microsoft's instructions for the macOS driver. If something fails, check the table below first, and tell the team what you saw.

---

## Troubleshooting

| What you see | What to do |
|---|---|
| **"No database settings found"** | `secrets.toml` doesn't exist, or you started the app from a different folder. `cd` into `gui`, check that `.streamlit/secrets.toml` exists (step 4), and start it again. |
| **"secrets.toml is missing a setting"** | A line is missing or misspelled. Compare your file with `secrets.example.toml`. |
| **"Can't connect … Can't open lib 'ODBC Driver 18 for SQL Server'"** or **"Data source name not found"** | The driver in `secrets.toml` isn't installed. macOS: redo step 2 and check `odbcinst -q -d`. Windows: use `driver = "SQL Server"`. |
| **"Can't connect … Login failed for user 'sa'"** | Wrong username or password. Use exactly what works in VS Code. |
| **"Can't connect … timeout"**, **"server was not found"**, or **"does not exist or access denied"** | The container isn't running, or the port is wrong. Start it in Docker Desktop and check the port with `docker ps`. Write the server as `localhost,1433`, with a comma. |
| **"Can't connect … SSL" / "certificate"** | Keep `trust_server_certificate = true`. |
| **"Could not find stored procedure …"** or **"Invalid object name …"** | The database is missing objects. Rerun the five scripts (step 1). |
| **"Time slot is already booked"** on a slot the app offered | Someone (or a test) took it after the page loaded. Pick another slot, or rerun the five scripts for a fresh database. |
| **macOS: `zsh: command not found: streamlit`** | The virtual environment isn't active. From `gui`, run `source .venv/bin/activate` first, or run `.venv/bin/streamlit run app.py`. |
| **macOS: `pip install` fails building `pyodbc`** | The driver isn't installed yet. Do step 2 first, then run `pip install -r requirements.txt` again. |
| **macOS: `python3 -m venv` uses an old Python** | Install a newer one (`brew install python@3.12`), delete the `.venv` folder, and redo step 3 with `python3.12 -m venv .venv`. |
| **Windows: `pip install` fails with "No such file or directory" and mentions "Long Path support"** | The repo's folder path is too long. Move the repo to a shorter path (e.g. `C:\Users\<you>\Documents\`), delete `gui\.venv`, and redo step 3. Or enable long paths once: open PowerShell **as administrator**, run `New-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem" -Name LongPathsEnabled -Value 1 -PropertyType DWORD -Force`, restart, then redo step 3. |
| **Windows: `python` opens the Microsoft Store** | Python isn't installed. Install it from python.org with "Add python.exe to PATH" ticked, then open a new terminal. |
| **The browser didn't open** | Open http://localhost:8501 yourself. |
| **"Port 8501 is already in use"** | The app is already running in another terminal. Use that one, or stop it with Ctrl+C. |

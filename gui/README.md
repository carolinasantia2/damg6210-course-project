# Appointment Booking GUI (P5-10, bonus)

A small [Streamlit](https://streamlit.io) app on top of `AppointmentBookingDB`.

| Page | What it does |
|---|---|
| **Customers** | Full CRUD on `dbo.Customer`: list, add, edit, delete |
| **Appointments** | Lists `vw_AppointmentDetails` (filter by status); **Book**, **Cancel**, and **Complete** through `usp_BookAppointment`, `usp_CancelAppointment`, and `usp_CompleteAppointment`, showing each procedure's outputs |

Every write with business rules goes through a stored procedure, so the rules and transactions stay in the database. The dropdowns only offer choices that should work (open future slots, the customer's own cards, and so on), but the procedures still check every rule. To try a call the procedure should refuse, turn on **Show taken slots too** under Book (e.g. book a slot that's already taken), or **Show every appointment** under Cancel or Complete.

Errors appear as readable messages, not crashes: the procedures' own `THROW` messages, plus plain-English versions of the Customer CHECK constraints, the unique email index, and the FK that blocks deleting a customer who has appointments.

`PaymentMethod.LastFourDigits` is encrypted (P5-01), so the app never reads it. Cards are shown as type and expiry, e.g. `Visa · exp 2028-08 (card #1)`.

## Files

```
gui/
├── app.py                          <- the two pages
├── db.py                           <- connection, query helpers, readable errors
├── requirements.txt
├── .streamlit/
│   ├── secrets.example.toml        <- copy to secrets.toml and fill in
│   └── secrets.toml                <- your settings and password (git-ignored, never committed)
└── screenshots/                    <- demo of every operation, including error cases
```

## Run it

Steps 1–3 are one-time setup. After that, starting the app is just step 4.

### 0. Build the database

The app needs `AppointmentBookingDB` with its tables, seed data, functions, views, and all three procedures.

- **After final assembly (P5-11):** run the 5 submission scripts in order: `create_tables.sql` → `insert_script.sql` → `encryption_script.sql` → `indexes_script.sql` → `psm_script.sql`.
- **Before that:** build the tables and seed as usual (section 3 of the main README), then run every file in `src/Programmability/Functions/`, then `Views/`, then `StoredProcedures/`. `usp_CompleteAppointment` is in PR #45 until it's merged; without it, everything works except **Complete**, which shows "Could not find stored procedure".

### 1. Install an ODBC driver (once)

**macOS (Homebrew):**

```bash
brew tap microsoft/mssql-release https://github.com/Microsoft/homebrew-mssql-release
brew install msodbcsql18
```

**Windows:** the built-in `SQL Server` driver works. Microsoft's "ODBC Driver 18 for SQL Server" also works if you have it.

### 2. Set up Python (once)

You need **Python 3.11 or newer** (pandas 3 requires it). Check with `python3 --version`. On macOS, the system `python3` can be older; install a newer one with `brew install python`.

From the repo root, create a virtual environment in `gui/.venv` and install the packages into it (`.venv` is git-ignored):

**macOS:**

```bash
cd gui
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

**Windows (PowerShell):**

```powershell
cd gui
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
```

### 3. Point it at your database (once)

Copy the example settings file, then open the copy and fill it in:

```bash
cp .streamlit/secrets.example.toml .streamlit/secrets.toml        # Windows: copy .streamlit\secrets.example.toml .streamlit\secrets.toml
```

Use the same server, login, and password you use to connect in VS Code. For SQL Server in Docker:

```toml
[database]
driver = "ODBC Driver 18 for SQL Server"   # Windows without Driver 18: "SQL Server"
server = "localhost,1433"                  # host,port your container publishes
database = "AppointmentBookingDB"
username = "sa"
password = "your password"
trust_server_certificate = true            # the Docker image uses a self-signed certificate
```

Not sure of the port? Run `docker ps`: the `PORTS` column shows e.g. `0.0.0.0:1433->1433/tcp`, and the first number is the one to use. The password is the `MSSQL_SA_PASSWORD` you set when you created the container.

`secrets.toml` is in `.gitignore`, so your password stays on your machine. Don't commit it, and don't paste it in the team chat.

### 4. Start the app

Make sure the Docker container is running, then from the `gui` folder, with the virtual environment active:

```bash
streamlit run app.py
```

It opens at http://localhost:8501. Stop it with Ctrl+C.

In a new terminal, activate the environment again first (`source .venv/bin/activate`, or `.venv\Scripts\activate` on Windows). If you'd rather not activate it, run `.venv/bin/streamlit run app.py` (Windows: `.venv\Scripts\streamlit run app.py`).

The first time you run Streamlit, it asks for an email address in the terminal. That's optional: press Enter to skip it.

## Demo screenshots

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
| 09 | Complete: amount charged shown (total minus deposit) |
| 10 | Error: completing an appointment that's already completed |
| 11 | Cancel: fee and refund shown |

## What's been tested

Tested on Windows against a fresh rebuild of the database: every operation above, including the error cases, through Streamlit's `AppTest` and by hand in the browser (see `screenshots/`). Also run on Windows against SQL Server in Docker with the `sa` login and the built-in `SQL Server` driver. **Not yet tested:** macOS. If it fails for you, check the troubleshooting table below first.

## Troubleshooting

| Message | Fix |
|---|---|
| "No database settings found" | `secrets.toml` is missing, or you started Streamlit from another folder. Run it from `gui/`. |
| "Can't connect to SQL Server: ... Data source name not found" | The `driver` name doesn't match an installed driver. On macOS, install `msodbcsql18`. |
| "Can't connect ... Login failed" | Check `username` and `password`, and that the Docker container is running. |
| "Can't connect ... SSL / encryption" | Use `driver = "ODBC Driver 18 for SQL Server"` and keep `trust_server_certificate = true`. |
| "Could not find stored procedure ..." or "Invalid object name ..." | The database is missing functions, views, or procedures. See step 0. |
| `streamlit: command not found` | The virtual environment isn't active. See the note under step 4. |

"""Database access for the GUI: one connection, two helpers, readable errors.

Connection settings come from gui/.streamlit/secrets.toml, which is
git-ignored (copy gui/.streamlit/secrets.example.toml). The GUI never
re-implements a business rule: every write that has one goes through a
stored procedure, so the rules and transactions stay in SQL Server.
"""
import re

import pandas as pd
import pyodbc
import streamlit as st


def _connection_string(cfg) -> str:
    parts = [
        "DRIVER={" + cfg["driver"] + "}",
        "SERVER=" + cfg["server"],
        "DATABASE=" + cfg.get("database", "AppointmentBookingDB"),
    ]
    if cfg.get("trusted_connection"):
        parts.append("Trusted_Connection=yes")
    else:
        parts.append("UID=" + cfg["username"])
        # Braces let the password contain ; or = safely.
        parts.append("PWD={" + str(cfg["password"]).replace("}", "}}") + "}")
    if cfg.get("trust_server_certificate"):
        # The SQL Server Docker image uses a self-signed certificate.
        parts.append("TrustServerCertificate=yes")
    return ";".join(parts) + ";"


@st.cache_resource(show_spinner=False)
def get_connection():
    # autocommit: each stored procedure manages its own transaction.
    # timeout: fail within 10 s with a message instead of hanging.
    return pyodbc.connect(_connection_string(st.secrets["database"]), autocommit=True, timeout=10)


def _cursor():
    """A cursor on a live connection. If the cached connection dropped
    (e.g. the Docker container restarted), reconnect once."""
    conn = get_connection()
    try:
        conn.execute("SELECT 1").fetchone()
    except pyodbc.Error:
        get_connection.clear()
        conn = get_connection()
    return conn.cursor()


def query(sql: str, params=()) -> pd.DataFrame:
    """Run a SELECT and return the rows as a DataFrame."""
    cur = _cursor()
    cur.execute(sql, params)
    cols = [c[0] for c in cur.description]
    return pd.DataFrame.from_records([tuple(r) for r in cur.fetchall()], columns=cols)


def execute(sql: str, params=()):
    """Run a statement or batch; return the first row of its first result set, if any."""
    cur = _cursor()
    cur.execute(sql, params)
    while cur.description is None:
        if not cur.nextset():
            return None
    return cur.fetchone()


# Constraint and index names (from src/Tables/02_booking_core/dbo.Customer.sql)
# -> what the user should do about it.
_FRIENDLY = {
    "CK_Customer_HasContact": "Enter a phone number or an email (at least one is required).",
    "CK_Customer_PreferredContact": "The preferred contact must be on file: Email needs an email address, Phone or SMS needs a phone number.",
    "CK_Customer_Email": "That email doesn't look valid (expected something like name@example.com).",
    "UQ_Customer_Email": "Another customer already uses that email address.",
}


def friendly_error(exc: Exception) -> str:
    """Turn a pyodbc error into one readable sentence."""
    raw = str(exc.args[1]) if len(exc.args) > 1 else str(exc)
    for name, text in _FRIENDLY.items():
        if name in raw:
            return text
    if "REFERENCE constraint" in raw:
        return ("This record is still used elsewhere (for example, the customer has "
                "appointments, saved cards, or notifications), so it can't be deleted.")
    # Otherwise keep the server's own message (e.g. a procedure's THROW): the
    # first text after a "[SQL Server]" prefix, minus "(50006) (SQLExecDirectW)".
    found = re.findall(r"\[SQL Server\]([^\[]*)", raw)
    msg = found[0] if found else raw
    msg = re.sub(r"\s*\(\d+\)", "", msg)
    msg = re.sub(r"\s*\(SQL\w+\)", "", msg)
    return msg.strip(" ;") or raw

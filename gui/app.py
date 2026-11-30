"""Appointment Booking: a small CRUD GUI for the P5 database (P5-10, bonus).

Run from the repo root:  streamlit run gui/app.py
Customers: full create / read / update / delete.
Appointments: list from vw_AppointmentDetails; book, cancel, and complete
through usp_BookAppointment, usp_CancelAppointment, usp_CompleteAppointment.
The dropdowns only offer choices that should work; the procedures still
check every rule, and their error messages are shown as-is.
"""
import pandas as pd
import pyodbc
import streamlit as st

from db import execute, friendly_error, get_connection, query

st.set_page_config(page_title="Appointment Booking", page_icon="📅", layout="wide")


# ---------- small helpers ----------
def flash(kind: str, text: str):
    """Show a message after the next rerun (so tables refresh first)."""
    st.session_state["flash"] = (kind, text)
    st.rerun()


def show_flash():
    if "flash" in st.session_state:
        kind, text = st.session_state.pop("flash")
        getattr(st, kind)(text)


def hhmm(t) -> str:
    return str(t)[:5]


def run_write(action, success_text_fn, reset_key=None):
    """Run a write; on a database error show a readable message instead of crashing.
    On success, bumping reset_key gives that form fresh (empty) widgets."""
    try:
        result = action()
    except pyodbc.Error as exc:
        st.error(friendly_error(exc))
        return
    if reset_key:
        st.session_state[reset_key] = st.session_state.get(reset_key, 0) + 1
    flash("success", success_text_fn(result))


def section(label: str, options, key: str) -> str:
    """A horizontal picker that, unlike st.tabs, keeps its choice across reruns."""
    return st.radio(label, options, horizontal=True, key=key, label_visibility="collapsed")


def cards_for(customer_id: int):
    """Saved cards for a customer. LastFourDigits is encrypted, so it is never read."""
    df = query("SELECT PaymentMethodID, CardType, ExpirationDate FROM dbo.PaymentMethod "
               "WHERE CustomerID = ? ORDER BY PaymentMethodID", (customer_id,))
    options = {None: "None (cash)"}
    for r in df.itertuples():
        options[int(r.PaymentMethodID)] = f"{r.CardType} · exp {str(r.ExpirationDate)[:7]} (card #{r.PaymentMethodID})"
    return options


def appointment_options(where_sql: str):
    """Appointments as {AppointmentID: label}, one label per appointment."""
    df = query(f"""
        SELECT a.AppointmentID, dbo.fn_CustomerFullName(a.CustomerID) AS CustomerName, a.CustomerID,
               core.ServiceName, core.SlotDate, core.StartTime,
               STUFF((SELECT DISTINCT ', ' + s.Status FROM dbo.AppointmentService s
                       WHERE s.AppointmentID = a.AppointmentID FOR XML PATH('')), 1, 2, '') AS Statuses,
               dbo.fn_AppointmentTotal(a.AppointmentID) AS Total
          FROM dbo.Appointment a
          CROSS APPLY (SELECT TOP 1 v.ServiceName, v.SlotDate, v.StartTime
                         FROM dbo.vw_AppointmentDetails v
                        WHERE v.AppointmentID = a.AppointmentID AND v.IsAddOn = 0) core
         WHERE {where_sql}
         ORDER BY a.AppointmentID DESC""")
    labels = {int(r.AppointmentID): f"#{r.AppointmentID} · {r.CustomerName} · {r.ServiceName} · "
                                     f"{r.SlotDate} {hhmm(r.StartTime)} · {r.Statuses} · ${r.Total}"
              for r in df.itertuples()}
    customers = {int(r.AppointmentID): int(r.CustomerID) for r in df.itertuples()}
    return labels, customers


# ---------- connection check ----------
try:
    get_connection()
except (KeyError, FileNotFoundError):
    st.error("No database settings found. Copy gui/.streamlit/secrets.example.toml to "
             "gui/.streamlit/secrets.toml and fill it in (see gui/README.md).")
    st.stop()
except pyodbc.Error as exc:
    st.error("Can't connect to SQL Server: " + friendly_error(exc))
    st.info("Check that SQL Server (Docker) is running and that the settings in "
            "gui/.streamlit/secrets.toml are right.")
    st.stop()

st.sidebar.title("📅 Appointment Booking")
page = st.sidebar.radio("Page", ["Customers", "Appointments"])
st.sidebar.caption("DAMG 6210 · P5-10 (bonus GUI)")


# ======================================================================
# Customers: full CRUD
# ======================================================================
def customer_form(key: str, current=None):
    """The add/edit fields. Empty phone or email becomes NULL."""
    # A NULL read through pandas arrives as NaN, which would show (and save) as "nan".
    c = {k: ("" if pd.isna(v) else v) for k, v in (current or {}).items()}
    col1, col2 = st.columns(2)
    first = col1.text_input("First name *", value=c.get("FirstName", ""), max_chars=50, key=key + "first")
    last = col2.text_input("Last name *", value=c.get("LastName", ""), max_chars=50, key=key + "last")
    phone = col1.text_input("Phone", value=c.get("PhoneNumber", ""), max_chars=20, key=key + "phone")
    email = col2.text_input("Email", value=c.get("Email", ""), max_chars=255, key=key + "email")
    choices = ["Email", "Phone", "SMS"]
    pref = st.selectbox("Preferred contact *", choices,
                        index=choices.index(c["CustomerPreferredContact"]) if c else 0, key=key + "pref")
    return (first.strip(), last.strip(), phone.strip() or None, email.strip() or None, pref)


def customers_page():
    st.header("Customers")
    show_flash()
    df = query("SELECT CustomerID, FirstName, LastName, PhoneNumber, Email, "
               "CustomerPreferredContact, RegistrationDate FROM dbo.Customer ORDER BY CustomerID")
    st.dataframe(df, hide_index=True, width="stretch")

    names = {int(r.CustomerID): f"#{r.CustomerID} · {r.FirstName} {r.LastName}" for r in df.itertuples()}
    action = section("Customer action", ["➕ Add", "✏️ Edit", "🗑️ Delete"], "customer_action")

    if action == "➕ Add":
        with st.form("add_customer"):
            first, last, phone, email, pref = customer_form(f"add_{st.session_state.get('add_n', 0)}_")
            if st.form_submit_button("Add customer", type="primary"):
                if not first or not last:
                    st.error("First and last name are required.")
                else:
                    run_write(
                        lambda: execute(
                            "SET NOCOUNT ON; INSERT INTO dbo.Customer (FirstName, LastName, PhoneNumber, Email, "
                            "CustomerPreferredContact) VALUES (?, ?, ?, ?, ?); SELECT CAST(SCOPE_IDENTITY() AS INT);",
                            (first, last, phone, email, pref)),
                        lambda row: f"Added {first} {last} as customer #{row[0]}.",
                        reset_key="add_n")

    elif action == "✏️ Edit":
        cid = st.selectbox("Customer to edit", list(names), format_func=names.get, key="edit_pick")
        if cid is not None:
            current = df[df.CustomerID == cid].iloc[0].to_dict()
            with st.form("edit_customer"):
                first, last, phone, email, pref = customer_form(f"edit_{cid}_", current)
                if st.form_submit_button("Save changes", type="primary"):
                    if not first or not last:
                        st.error("First and last name are required.")
                    else:
                        run_write(
                            lambda: execute(
                                "UPDATE dbo.Customer SET FirstName = ?, LastName = ?, PhoneNumber = ?, Email = ?, "
                                "CustomerPreferredContact = ? WHERE CustomerID = ?",
                                (first, last, phone, email, pref, cid)),
                            lambda _: f"Saved changes to customer #{cid}.")

    else:
        cid = st.selectbox("Customer to delete", list(names), format_func=names.get, key="delete_pick")
        sure = st.checkbox("Yes, permanently delete this customer",
                           key=f"delete_sure_{st.session_state.get('delete_n', 0)}")
        if st.button("Delete customer", type="primary", disabled=not sure):
            run_write(lambda: execute("DELETE FROM dbo.Customer WHERE CustomerID = ?", (cid,)),
                      lambda _: f"Deleted customer #{cid}.", reset_key="delete_n")


# ======================================================================
# Appointments: list + book / cancel / complete through the procedures
# ======================================================================
# Future slots of the right length whose staff member performs the service
# (the ? is the ServiceID). Taken = 1 when a Confirmed or Completed booking holds it.
SLOT_SQL = """
SELECT * FROM (
    SELECT ts.TimeSlotID, ts.Date, ts.StartTime, ts.EndTime,
           st.FirstName + ' ' + st.LastName AS StaffName, l.City, l.LocationID,
           CASE WHEN EXISTS (SELECT 1 FROM dbo.AppointmentService aps
                              WHERE aps.TimeSlotID = ts.TimeSlotID AND aps.Status IN ('Confirmed', 'Completed'))
                THEN 1 ELSE 0 END AS Taken
      FROM dbo.TimeSlot ts
      JOIN dbo.StaffAvailability sa ON sa.StaffAvailabilityID = ts.StaffAvailabilityID
      JOIN dbo.Staff st             ON st.StaffID = sa.StaffID
      JOIN dbo.Location l           ON l.LocationID = st.LocationID
      JOIN dbo.StaffService ss      ON ss.StaffID = sa.StaffID AND ss.ServiceID = ?
      JOIN dbo.Service sv           ON sv.ServiceID = ss.ServiceID
     WHERE DATEDIFF(MINUTE, ts.StartTime, ts.EndTime) = sv.EstimatedDuration
       AND CAST(ts.Date AS DATETIME) + CAST(ts.StartTime AS DATETIME) > GETDATE()
) AS s
WHERE 1 = 1
"""
OPEN_SLOT_SQL = SLOT_SQL + " AND s.Taken = 0"


def slot_label(r) -> str:
    taken = " · TAKEN" if getattr(r, "Taken", 0) else ""
    return f"Slot #{r.TimeSlotID} · {r.Date} {hhmm(r.StartTime)}-{hhmm(r.EndTime)} · {r.StaffName} ({r.City}){taken}"


def book_tab():
    customers = query("SELECT CustomerID, dbo.fn_CustomerFullName(CustomerID) AS Name FROM dbo.Customer ORDER BY CustomerID")
    services = query("SELECT sv.ServiceID, sv.Name, b.Name AS Business, sv.Price, sv.EstimatedDuration "
                     "FROM dbo.Service sv JOIN dbo.ServiceCategory sc ON sc.ServiceCategoryID = sv.ServiceCategoryID "
                     "JOIN dbo.Business b ON b.BusinessID = sc.BusinessID ORDER BY b.Name, sv.Name")
    cust_names = {int(r.CustomerID): f"#{r.CustomerID} · {r.Name}" for r in customers.itertuples()}
    svc_names = {int(r.ServiceID): f"{r.Business} · {r.Name} (${r.Price}, {r.EstimatedDuration} min)"
                 for r in services.itertuples()}

    col1, col2 = st.columns(2)
    cust = col1.selectbox("Customer", list(cust_names), format_func=cust_names.get)
    svc = col2.selectbox("Service", list(svc_names), format_func=svc_names.get)

    show_taken = st.toggle("Show taken slots too (to try a booking the procedure should refuse)", key="book_all")
    slots = query((SLOT_SQL if show_taken else OPEN_SLOT_SQL) + " ORDER BY s.Date, s.StartTime", (svc,))
    if slots.empty:
        st.info("No open future slots for this service. Pick another service.")
        return
    slot_names = {int(r.TimeSlotID): slot_label(r) for r in slots.itertuples()}
    slot = st.selectbox("Time slot (future, right length, staff performs it)", list(slot_names),
                        format_func=slot_names.get)
    chosen = slots[slots.TimeSlotID == slot].iloc[0]

    addon_svc = addon_slot = None
    if st.checkbox("Add an add-on service (same day, right after, same location)"):
        addons = query(
            "SELECT DISTINCT sv.ServiceID FROM dbo.Service sv JOIN dbo.StaffService ss ON ss.ServiceID = sv.ServiceID "
            "JOIN dbo.Staff st ON st.StaffID = ss.StaffID WHERE st.LocationID = ? AND sv.ServiceID <> ?",
            (int(chosen.LocationID), svc))
        addon_ids = [int(x) for x in addons.ServiceID if int(x) in svc_names]
        if not addon_ids:
            st.info("This location offers no other service to add.")
        else:
            addon_svc = st.selectbox("Add-on service", addon_ids, format_func=svc_names.get)
            addon_slots = query(
                OPEN_SLOT_SQL + " AND s.Date = ? AND s.StartTime >= ? AND s.LocationID = ?"
                                " ORDER BY s.StartTime",
                (addon_svc, chosen.Date, chosen.EndTime, int(chosen.LocationID)))
            if addon_slots.empty:
                st.info("No open slot for that add-on right after this one. Try another add-on or slot.")
                addon_svc = None
            else:
                names = {int(r.TimeSlotID): slot_label(r) for r in addon_slots.itertuples()}
                addon_slot = st.selectbox("Add-on time slot", list(names), format_func=names.get)

    cards = cards_for(cust)
    col1, col2 = st.columns(2)
    card = col1.selectbox("Pay the deposit with", list(cards), format_func=cards.get, key="book_card")
    deposit = col2.number_input("Deposit ($, 0 = no deposit)", min_value=0.0, step=5.0, value=0.0)

    if st.button("Book appointment", type="primary"):
        run_write(
            lambda: execute(
                "SET NOCOUNT ON; DECLARE @id INT; "
                "EXEC dbo.usp_BookAppointment @CustomerID = ?, @ServiceID = ?, @TimeSlotID = ?, "
                "@AddOnServiceID = ?, @AddOnTimeSlotID = ?, @PaymentMethodID = ?, @DepositAmount = ?, "
                "@AppointmentID = @id OUTPUT; SELECT @id;",
                (cust, svc, slot, addon_svc, addon_slot, card, deposit if deposit > 0 else None)),
            lambda row: f"Booked appointment #{row[0]}. A confirmation notification was recorded.")


def cancel_tab():
    show_all = st.toggle("Show every appointment (to try a cancellation the procedure should refuse)", key="cancel_all")
    where = "1 = 1" if show_all else (
        "NOT EXISTS (SELECT 1 FROM dbo.Cancellation c WHERE c.AppointmentID = a.AppointmentID) "
        "AND NOT EXISTS (SELECT 1 FROM dbo.AppointmentService s WHERE s.AppointmentID = a.AppointmentID AND s.Status = 'Completed') "
        "AND CAST(core.SlotDate AS DATETIME) + CAST(core.StartTime AS DATETIME) > GETDATE()")
    labels, _ = appointment_options(where)
    if not labels:
        st.info("No upcoming appointments to cancel. Book one first.")
        return
    appt = st.selectbox("Appointment", list(labels), format_func=labels.get, key="cancel_pick")
    col1, col2 = st.columns(2)
    by = col1.radio("Cancelled by", ["Customer", "Business"], horizontal=True)
    reason = col2.text_input("Reason (optional)", max_chars=255)
    if st.button("Cancel appointment", type="primary"):
        run_write(
            lambda: execute(
                "SET NOCOUNT ON; DECLARE @fee DECIMAL(10,2), @refund DECIMAL(10,2); "
                "EXEC dbo.usp_CancelAppointment @AppointmentID = ?, @CancelledBy = ?, @Reason = ?, "
                "@FeeCharged = @fee OUTPUT, @RefundAmount = @refund OUTPUT; SELECT @fee, @refund;",
                (appt, by, reason.strip() or None)),
            lambda row: f"Cancelled appointment #{appt}. Fee charged: ${row[0]} · refund: ${row[1]}.")


def complete_tab():
    show_all = st.toggle("Show every appointment (to try a completion the procedure should refuse)", key="complete_all")
    where = "1 = 1" if show_all else (
        "NOT EXISTS (SELECT 1 FROM dbo.Cancellation c WHERE c.AppointmentID = a.AppointmentID) "
        "AND EXISTS (SELECT 1 FROM dbo.AppointmentService s WHERE s.AppointmentID = a.AppointmentID AND s.Status = 'Confirmed')")
    labels, owners = appointment_options(where)
    if not labels:
        st.info("No confirmed appointments to complete. Book one first.")
        return
    appt = st.selectbox("Appointment", list(labels), format_func=labels.get, key="complete_pick")
    cards = cards_for(owners[appt])
    card = st.selectbox("Pay the balance with", list(cards), format_func=cards.get, key="complete_card")
    if st.button("Complete appointment", type="primary"):
        run_write(
            lambda: execute(
                "SET NOCOUNT ON; DECLARE @pay INT, @amt DECIMAL(10,2); "
                "EXEC dbo.usp_CompleteAppointment @AppointmentID = ?, @PaymentMethodID = ?, "
                "@PaymentID = @pay OUTPUT, @AmountCharged = @amt OUTPUT; SELECT @pay, @amt;",
                (appt, card)),
            lambda row: f"Completed appointment #{appt}. Charged ${row[1]} (payment #{row[0]}).")


def appointments_page():
    st.header("Appointments")
    show_flash()
    df = query("SELECT AppointmentID, CustomerName, BusinessName, LocationCity, ServiceName, IsAddOn, "
               "StaffName, SlotDate, StartTime, EndTime, Status, Price FROM dbo.vw_AppointmentDetails")
    statuses = sorted(df.Status.unique())
    # Keyed on the set of statuses, so a status that appears later (e.g. the
    # first Confirmed booking) starts selected instead of hidden.
    picked = st.multiselect("Status", statuses, default=statuses, key="status_" + "_".join(statuses))
    view = df[df.Status.isin(picked)].sort_values(["AppointmentID", "IsAddOn"], ascending=[False, True])
    st.dataframe(view, hide_index=True, width="stretch", height=280)

    action = section("Appointment action", ["📅 Book", "✖️ Cancel", "✅ Complete"], "appointment_action")
    if action == "📅 Book":
        book_tab()
    elif action == "✖️ Cancel":
        cancel_tab()
    else:
        complete_tab()


# Writes already show their own errors (run_write). This catches the rest,
# e.g. a read that fails because SQL Server went away mid-session.
try:
    if page == "Customers":
        customers_page()
    else:
        appointments_page()
except pyodbc.Error as exc:
    st.error("Database error: " + friendly_error(exc))
    st.info("If SQL Server or its Docker container was restarted, reload the page.")

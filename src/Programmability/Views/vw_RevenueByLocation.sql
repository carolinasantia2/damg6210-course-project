-- vw_RevenueByLocation: one row per location (all of them, including
-- locations with no revenue yet), with completed appointments and money in.
-- Used by: the Tableau dashboard (P5-09; revenue by business and location).
--
-- Money columns:
--   AmountCharged = payments that went through ('Completed' or 'Refunded';
--                   'Failed' and 'Pending' charges never collected anything)
--   AmountRefunded = money returned through cancellations
--   NetRevenue     = AmountCharged - AmountRefunded (what the location kept)
-- This counts a cancellation fee kept from a partly refunded deposit (the
-- payment is marked 'Refunded', but the fee is still revenue), and a whole
-- deposit kept as a late fee (the payment stays 'Completed').
--
-- An appointment's location isn't stored on the appointment: it comes from
-- the core service row (ParentAppointmentServiceID IS NULL) -> Staff ->
-- Location. Using only the core row keeps add-ons from counting twice.
-- Totals are computed in separate subqueries before joining, so payments
-- and appointments don't multiply each other's rows.
CREATE OR ALTER VIEW dbo.vw_RevenueByLocation
AS
WITH AppointmentLocation AS (
    SELECT aps.AppointmentID, st.LocationID, aps.Status
    FROM dbo.AppointmentService aps
    JOIN dbo.Staff st ON st.StaffID = aps.StaffID
    WHERE aps.ParentAppointmentServiceID IS NULL
),
Completed AS (
    SELECT LocationID, COUNT(*) AS CompletedAppointments
    FROM AppointmentLocation
    WHERE Status = 'Completed'
    GROUP BY LocationID
),
Charged AS (
    SELECT al.LocationID, SUM(p.Amount) AS AmountCharged
    FROM dbo.Payment p
    JOIN AppointmentLocation al ON al.AppointmentID = p.AppointmentID
    WHERE p.Status IN ('Completed', 'Refunded')
    GROUP BY al.LocationID
),
Refunded AS (
    SELECT al.LocationID, SUM(c.RefundAmount) AS AmountRefunded
    FROM dbo.Cancellation c
    JOIN AppointmentLocation al ON al.AppointmentID = c.AppointmentID
    GROUP BY al.LocationID
)
SELECT l.LocationID,
       b.Name                                                   AS BusinessName,
       l.City,
       ISNULL(co.CompletedAppointments, 0)                      AS CompletedAppointments,
       ISNULL(ch.AmountCharged, 0.00)                           AS AmountCharged,
       ISNULL(rf.AmountRefunded, 0.00)                          AS AmountRefunded,
       ISNULL(ch.AmountCharged, 0.00) - ISNULL(rf.AmountRefunded, 0.00)
                                                                AS NetRevenue
FROM dbo.Location l
JOIN dbo.Business b ON b.BusinessID  = l.BusinessID
LEFT JOIN Completed co ON co.LocationID = l.LocationID
LEFT JOIN Charged   ch ON ch.LocationID = l.LocationID
LEFT JOIN Refunded  rf ON rf.LocationID = l.LocationID;
GO
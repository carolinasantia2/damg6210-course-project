-- vw_StaffUtilization: one row per staff member (all of them, including
-- staff with no bookings), with how many services they have upcoming,
-- completed, and cancelled. Core services and add-ons both count, since
-- each is work the staff member was booked for.
-- Used by: the Tableau dashboard (P5-09, optional staff visual).
CREATE OR ALTER VIEW dbo.vw_StaffUtilization
AS
WITH Counts AS (
    SELECT StaffID,
           SUM(CASE WHEN Status = 'Confirmed' THEN 1 ELSE 0 END) AS ServicesConfirmed,
           SUM(CASE WHEN Status = 'Completed' THEN 1 ELSE 0 END) AS ServicesCompleted,
           SUM(CASE WHEN Status = 'Cancelled' THEN 1 ELSE 0 END) AS ServicesCancelled
    FROM dbo.AppointmentService
    GROUP BY StaffID
)
SELECT st.StaffID,
       st.FirstName + ' ' + st.LastName   AS StaffName,
       st.Role,
       b.Name                             AS BusinessName,
       l.City,
       ISNULL(c.ServicesConfirmed, 0)     AS ServicesConfirmed,
       ISNULL(c.ServicesCompleted, 0)     AS ServicesCompleted,
       ISNULL(c.ServicesCancelled, 0)     AS ServicesCancelled
FROM dbo.Staff st
JOIN dbo.Location l ON l.LocationID = st.LocationID
JOIN dbo.Business b ON b.BusinessID = l.BusinessID
LEFT JOIN Counts c  ON c.StaffID    = st.StaffID;
GO
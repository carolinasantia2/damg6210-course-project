-- vw_CancellationSummary: one row per location (all of them, including
-- locations with no cancellations), with who cancelled and where the money
-- went.
-- Used by: the Tableau dashboard (P5-09; Customer vs Business cancellations,
-- fees kept vs refunds given).
-- The location comes from the cancelled appointment's core service row ->
-- Staff -> Location (see vw_RevenueByLocation for why only the core row).
CREATE OR ALTER VIEW dbo.vw_CancellationSummary
AS
WITH CancellationLocation AS (
    SELECT st.LocationID, c.CancelledBy, c.FeeCharged, c.RefundAmount
    FROM dbo.Cancellation c
    JOIN dbo.AppointmentService aps ON aps.AppointmentID = c.AppointmentID
                                   AND aps.ParentAppointmentServiceID IS NULL
    JOIN dbo.Staff st               ON st.StaffID = aps.StaffID
),
Totals AS (
    SELECT LocationID,
           COUNT(*)                                              AS TotalCancellations,
           SUM(CASE WHEN CancelledBy = 'Customer' THEN 1 ELSE 0 END) AS CancelledByCustomer,
           SUM(CASE WHEN CancelledBy = 'Business' THEN 1 ELSE 0 END) AS CancelledByBusiness,
           SUM(FeeCharged)                                       AS TotalFeesKept,
           SUM(RefundAmount)                                     AS TotalRefunded
    FROM CancellationLocation
    GROUP BY LocationID
)
SELECT l.LocationID,
       b.Name                               AS BusinessName,
       l.City,
       ISNULL(t.TotalCancellations, 0)      AS TotalCancellations,
       ISNULL(t.CancelledByCustomer, 0)     AS CancelledByCustomer,
       ISNULL(t.CancelledByBusiness, 0)     AS CancelledByBusiness,
       ISNULL(t.TotalFeesKept, 0.00)        AS TotalFeesKept,
       ISNULL(t.TotalRefunded, 0.00)        AS TotalRefunded
FROM dbo.Location l
JOIN dbo.Business b ON b.BusinessID = l.BusinessID
LEFT JOIN Totals t  ON t.LocationID = l.LocationID;
GO
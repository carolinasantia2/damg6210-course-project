-- ---------- Tests: reporting views (P5-05) ----------
-- Run after the views are created. Every row should show Result = 'OK'.
--
-- Section 1 reconciles each view against the base tables, so it passes
-- no matter how many bookings have been added (e.g., by
-- tests/06_book_appointment_data_rows.sql). Section 2 checks exact values from
-- the seed data, so run it on a fresh rebuild, before test 06.

-- 1. Views agree with the base tables
SELECT r.CheckName, r.Expected, r.Actual,
       CASE WHEN r.Actual = r.Expected THEN 'OK' ELSE 'CHECK' END AS Result
FROM (
    SELECT 'vw_AppointmentDetails: one row per AppointmentService' AS CheckName,
           CAST((SELECT COUNT(*) FROM dbo.AppointmentService) AS DECIMAL(12,2)) AS Expected,
           CAST((SELECT COUNT(*) FROM dbo.vw_AppointmentDetails) AS DECIMAL(12,2)) AS Actual

    UNION ALL SELECT 'vw_RevenueByLocation: one row per location',
           (SELECT COUNT(*) FROM dbo.Location),
           (SELECT COUNT(*) FROM dbo.vw_RevenueByLocation)

    UNION ALL SELECT 'vw_RevenueByLocation: charged = successful payments',
           (SELECT ISNULL(SUM(Amount), 0) FROM dbo.Payment WHERE Status IN ('Completed', 'Refunded')),
           (SELECT SUM(AmountCharged) FROM dbo.vw_RevenueByLocation)

    UNION ALL SELECT 'vw_RevenueByLocation: refunded = cancellation refunds',
           (SELECT ISNULL(SUM(RefundAmount), 0) FROM dbo.Cancellation),
           (SELECT SUM(AmountRefunded) FROM dbo.vw_RevenueByLocation)

    UNION ALL SELECT 'vw_RevenueByLocation: completed = completed core services',
           (SELECT COUNT(*) FROM dbo.AppointmentService
             WHERE ParentAppointmentServiceID IS NULL AND Status = 'Completed'),
           (SELECT SUM(CompletedAppointments) FROM dbo.vw_RevenueByLocation)

    UNION ALL SELECT 'vw_CancellationSummary: one row per location',
           (SELECT COUNT(*) FROM dbo.Location),
           (SELECT COUNT(*) FROM dbo.vw_CancellationSummary)

    UNION ALL SELECT 'vw_CancellationSummary: total = Cancellation rows',
           (SELECT COUNT(*) FROM dbo.Cancellation),
           (SELECT SUM(TotalCancellations) FROM dbo.vw_CancellationSummary)

    UNION ALL SELECT 'vw_CancellationSummary: Customer + Business = total',
           (SELECT SUM(TotalCancellations) FROM dbo.vw_CancellationSummary),
           (SELECT SUM(CancelledByCustomer + CancelledByBusiness) FROM dbo.vw_CancellationSummary)

    UNION ALL SELECT 'vw_CancellationSummary: fees = Cancellation fees',
           (SELECT ISNULL(SUM(FeeCharged), 0) FROM dbo.Cancellation),
           (SELECT SUM(TotalFeesKept) FROM dbo.vw_CancellationSummary)

    UNION ALL SELECT 'vw_StaffUtilization: one row per staff member',
           (SELECT COUNT(*) FROM dbo.Staff),
           (SELECT COUNT(*) FROM dbo.vw_StaffUtilization)

    UNION ALL SELECT 'vw_StaffUtilization: counts cover every service row',
           (SELECT COUNT(*) FROM dbo.AppointmentService),
           (SELECT SUM(ServicesConfirmed + ServicesCompleted + ServicesCancelled)
              FROM dbo.vw_StaffUtilization)
) AS r;

-- 2. Exact values from the seed data (fresh rebuild, before test 06)
SELECT r.CheckName, r.Expected, r.Actual,
       CASE WHEN r.Actual = r.Expected THEN 'OK' ELSE 'CHECK' END AS Result
FROM (
    SELECT 'Service rows in vw_AppointmentDetails' AS CheckName,
           CAST(21 AS DECIMAL(12,2)) AS Expected,
           CAST((SELECT COUNT(*) FROM dbo.vw_AppointmentDetails) AS DECIMAL(12,2)) AS Actual

    UNION ALL SELECT 'Net revenue, Chic Hair Co. (location 8)', 250.00,
           (SELECT NetRevenue FROM dbo.vw_RevenueByLocation WHERE LocationID = 8)

    UNION ALL SELECT 'Net revenue, Bloom Nail Bar (location 2): $10 fee kept', 10.00,
           (SELECT NetRevenue FROM dbo.vw_RevenueByLocation WHERE LocationID = 2)

    UNION ALL SELECT 'Net revenue, all locations', 615.00,
           (SELECT SUM(NetRevenue) FROM dbo.vw_RevenueByLocation)

    UNION ALL SELECT 'Cancellations by Customer', 8,
           (SELECT SUM(CancelledByCustomer) FROM dbo.vw_CancellationSummary)

    UNION ALL SELECT 'Cancellations by Business', 2,
           (SELECT SUM(CancelledByBusiness) FROM dbo.vw_CancellationSummary)

    UNION ALL SELECT 'Total fees kept', 35.00,
           (SELECT SUM(TotalFeesKept) FROM dbo.vw_CancellationSummary)

    UNION ALL SELECT 'Total refunded', 75.00,
           (SELECT SUM(TotalRefunded) FROM dbo.vw_CancellationSummary)

    UNION ALL SELECT 'Services completed (all staff)', 6,
           (SELECT SUM(ServicesCompleted) FROM dbo.vw_StaffUtilization)

    UNION ALL SELECT 'Services cancelled (all staff)', 15,
           (SELECT SUM(ServicesCancelled) FROM dbo.vw_StaffUtilization)
) AS r;
GO
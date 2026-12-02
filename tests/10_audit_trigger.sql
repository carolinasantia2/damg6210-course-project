-- ---------- Tests: trg_AppointmentService_StatusAudit (P5-04) ----------
-- Run after the audit table and the trigger are created. Every row should
-- show Result = 'OK'.
-- Everything runs inside a transaction that is rolled back at the end, so
-- this test leaves no data behind and can be run any number of times.

SET NOCOUNT ON;

DECLARE @Results TABLE (TestCase VARCHAR(80), Expected INT, Actual INT);
DECLARE @Before INT;

BEGIN TRAN;

-- 1. Single row: service 2 (appointment 2's color) Completed -> Confirmed
SET @Before = (SELECT COUNT(*) FROM dbo.AppointmentServiceAudit);
UPDATE dbo.AppointmentService SET Status = 'Confirmed' WHERE AppointmentServiceID = 2;
INSERT @Results VALUES ('Single-row update logs 1 row', 1,
    (SELECT COUNT(*) FROM dbo.AppointmentServiceAudit) - @Before);
INSERT @Results VALUES ('Logged row has Completed -> Confirmed', 1,
    (SELECT COUNT(*) FROM dbo.AppointmentServiceAudit
      WHERE AppointmentServiceID = 2 AND OldStatus = 'Completed' AND NewStatus = 'Confirmed'));

-- 2. Multi-row: both services on appointment 4 (IDs 4 and 18) in one UPDATE
SET @Before = (SELECT COUNT(*) FROM dbo.AppointmentServiceAudit);
UPDATE dbo.AppointmentService SET Status = 'Confirmed' WHERE AppointmentID = 4;
INSERT @Results VALUES ('Multi-row update logs 1 row per service', 2,
    (SELECT COUNT(*) FROM dbo.AppointmentServiceAudit) - @Before);

-- 3. No change: setting a status to what it already is logs nothing
SET @Before = (SELECT COUNT(*) FROM dbo.AppointmentServiceAudit);
UPDATE dbo.AppointmentService SET Status = Status WHERE AppointmentID = 4;
INSERT @Results VALUES ('Unchanged status logs nothing', 0,
    (SELECT COUNT(*) FROM dbo.AppointmentServiceAudit) - @Before);

-- 4. Mixed: one row changes, one doesn't. Service 18 is still 'Confirmed'
--    from step 2; setting both 4 and 18 to 'Confirmed' after moving 4 back
--    to 'Completed' should log only the row that changed.
UPDATE dbo.AppointmentService SET Status = 'Completed' WHERE AppointmentServiceID = 4;
SET @Before = (SELECT COUNT(*) FROM dbo.AppointmentServiceAudit);
UPDATE dbo.AppointmentService SET Status = 'Confirmed' WHERE AppointmentID = 4;
INSERT @Results VALUES ('Mixed update logs only the changed row', 1,
    (SELECT COUNT(*) FROM dbo.AppointmentServiceAudit) - @Before);

-- 5. Defaults filled in by the table, not the trigger
INSERT @Results VALUES ('ChangedAt and ChangedBy filled in', 1,
    CASE WHEN NOT EXISTS (SELECT 1 FROM dbo.AppointmentServiceAudit
                           WHERE ChangedAt IS NULL OR ChangedBy IS NULL OR ChangedBy = '')
         THEN 1 ELSE 0 END);

ROLLBACK;   -- undo every update and audit row above

SELECT TestCase, Expected, Actual,
       CASE WHEN Actual = Expected THEN 'OK' ELSE 'CHECK' END AS Result
FROM @Results;
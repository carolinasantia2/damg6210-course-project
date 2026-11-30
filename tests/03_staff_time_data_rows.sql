-- ---------- Tests: Staff & time cluster ----------
-- Run after the foundation and staff & time tables are created and seeded.
-- Sections 1 and 2 are pass/fail on Result = 'OK'. Every query in
-- section 3 should return 0 rows; any row returned is a problem row.
-- FK and CHECK rules are already enforced by the database, so they aren't
-- re-tested here. These tests cover what the constraints can't enforce.

-- 1. Row counts against the expected seed data.
--    A 'CHECK' means the seed file didn't fully run, or ran twice
--    (in which case drop, recreate, and reseed).
SELECT t.TableName, t.Expected, t.Actual,
       CASE WHEN t.Actual = t.Expected THEN 'OK' ELSE 'CHECK' END AS Result
FROM (
              SELECT 'Staff'             AS TableName, 15 AS Expected, (SELECT COUNT(*) FROM dbo.Staff)             AS Actual
    UNION ALL SELECT 'StaffService',                   30,             (SELECT COUNT(*) FROM dbo.StaffService)
    UNION ALL SELECT 'StaffAvailability',              20,             (SELECT COUNT(*) FROM dbo.StaffAvailability)
    UNION ALL SELECT 'TimeSlot',                       40,             (SELECT COUNT(*) FROM dbo.TimeSlot)
) AS t;

-- 2. Schema objects: confirms the current version of each CREATE file was
--    run. A 'CHECK' usually means an old copy of a file was run, or a
--    constraint was added/removed without updating this test.
SELECT s.ObjectType, s.Expected, s.Actual,
       CASE WHEN s.Actual = s.Expected THEN 'OK' ELSE 'CHECK' END AS Result
FROM (
    SELECT 'CHECK constraints (1 per table)' AS ObjectType, 4 AS Expected,
           (SELECT COUNT(*) FROM sys.check_constraints
             WHERE parent_object_id IN (OBJECT_ID('dbo.Staff'), OBJECT_ID('dbo.StaffService'),
                                        OBJECT_ID('dbo.StaffAvailability'), OBJECT_ID('dbo.TimeSlot'))) AS Actual
    UNION ALL SELECT 'Foreign keys (Staff 1, StaffService 2, StaffAvailability 1, TimeSlot 1)', 5,
           (SELECT COUNT(*) FROM sys.foreign_keys
             WHERE parent_object_id IN (OBJECT_ID('dbo.Staff'), OBJECT_ID('dbo.StaffService'),
                                        OBJECT_ID('dbo.StaffAvailability'), OBJECT_ID('dbo.TimeSlot')))
    UNION ALL SELECT 'UNIQUE constraints (Staff, StaffService, StaffAvailability)', 3,
           (SELECT COUNT(*) FROM sys.key_constraints
             WHERE type = 'UQ'
               AND parent_object_id IN (OBJECT_ID('dbo.Staff'), OBJECT_ID('dbo.StaffService'),
                                        OBJECT_ID('dbo.StaffAvailability')))
) AS s;

-- 3a. A staff member assigned a service that their own location's business
--     doesn't offer.
SELECT ss.StaffServiceID, ss.StaffID, st.LocationID, ss.ServiceID
FROM dbo.StaffService ss
JOIN dbo.Staff st           ON st.StaffID = ss.StaffID
JOIN dbo.Location l         ON l.LocationID = st.LocationID
JOIN dbo.Service sv         ON sv.ServiceID = ss.ServiceID
JOIN dbo.ServiceCategory sc ON sc.ServiceCategoryID = sv.ServiceCategoryID
WHERE sc.BusinessID <> l.BusinessID;

-- 3b. A time slot that falls outside its availability window (different
--     date, starts too early, or ends too late).
SELECT ts.TimeSlotID, ts.Date, ts.StartTime, ts.EndTime,
       sa.StaffAvailabilityID, sa.AvailabilityDate, sa.StartTime AS WindowStart, sa.EndTime AS WindowEnd
FROM dbo.TimeSlot ts
JOIN dbo.StaffAvailability sa ON sa.StaffAvailabilityID = ts.StaffAvailabilityID
WHERE ts.Date <> sa.AvailabilityDate
   OR ts.StartTime < sa.StartTime
   OR ts.EndTime   > sa.EndTime;

-- 3c. Two slots carved from the same window that overlap.
SELECT a.TimeSlotID AS SlotA, b.TimeSlotID AS SlotB, a.StaffAvailabilityID
FROM dbo.TimeSlot a
JOIN dbo.TimeSlot b
  ON b.StaffAvailabilityID = a.StaffAvailabilityID
 AND b.TimeSlotID > a.TimeSlotID
 AND a.StartTime < b.EndTime
 AND b.StartTime < a.EndTime;

-- 3d. Two availability windows for the same staff member that overlap on
--     the same day. The UNIQUE constraint only blocks an identical start
--     time, so 09:00-17:00 and 12:00-20:00 on one day would get through.
SELECT a.StaffAvailabilityID AS WindowA, b.StaffAvailabilityID AS WindowB,
       a.StaffID, a.AvailabilityDate
FROM dbo.StaffAvailability a
JOIN dbo.StaffAvailability b
  ON b.StaffID = a.StaffID
 AND b.AvailabilityDate = a.AvailabilityDate
 AND b.StaffAvailabilityID > a.StaffAvailabilityID
 AND a.StartTime < b.EndTime
 AND b.StartTime < a.EndTime;

-- 3e. A slot whose length doesn't match the duration of any service its
--     staff member performs. Slots are sized to one service, so a mismatch
--     means a typo in the times, or a slot that AppointmentService can't
--     pair with a service.
SELECT ts.TimeSlotID, sa.StaffID,
       DATEDIFF(MINUTE, ts.StartTime, ts.EndTime) AS SlotMinutes
FROM dbo.TimeSlot ts
JOIN dbo.StaffAvailability sa ON sa.StaffAvailabilityID = ts.StaffAvailabilityID
WHERE NOT EXISTS (
    SELECT 1
      FROM dbo.StaffService ss
      JOIN dbo.Service sv ON sv.ServiceID = ss.ServiceID
     WHERE ss.StaffID = sa.StaffID
       AND sv.EstimatedDuration = DATEDIFF(MINUTE, ts.StartTime, ts.EndTime));
GO
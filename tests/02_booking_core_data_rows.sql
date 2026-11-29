-- ---------- Tests: Booking core cluster ----------
-- Run after the core tables are created and seeded. Sections 1-3 are
-- pass/fail: every row should show Result = 'OK'. Section 4 is a
-- reference listing, not a test.
-- These tests only check things the constraints CAN'T enforce on their
-- own (cross-table rules, duplicates across rows, whether the current
-- version of each file was run). FK and CHECK rules are already
-- enforced by the database, so they aren't re-tested here.
--
-- Requires encryption_script.sql (P5-01) to have run: section 2 opens the
-- symmetric key to compare card digits, and section 3 expects
-- PaymentMethod.LastFourDigits to be encrypted. Full run order:
-- create -> insert -> encryption -> indexes -> psm.

-- 1. Row counts against the expected seed data.
--    A 'CHECK' means the seed file didn't fully run, or ran twice
--    (in which case drop, recreate, and reseed).
SELECT t.TableName, t.Expected, t.Actual,
       CASE WHEN t.Actual = t.Expected THEN 'OK' ELSE 'CHECK' END AS Result
FROM (
              SELECT 'Customer'      AS TableName, 12 AS Expected, (SELECT COUNT(*) FROM dbo.Customer)      AS Actual
    UNION ALL SELECT 'Appointment',                15,             (SELECT COUNT(*) FROM dbo.Appointment)
    UNION ALL SELECT 'PaymentMethod',              12,             (SELECT COUNT(*) FROM dbo.PaymentMethod)
) AS t;

-- 2. Data sanity: rules that span rows or tables. Each counts problem
--    rows, so 0 = OK. The key is opened because encryption produces
--    different bytes every time, even for the same digits, so duplicate
--    cards can only be found by comparing the decrypted values.
OPEN SYMMETRIC KEY SymKey_PaymentMethod
    DECRYPTION BY CERTIFICATE Cert_PaymentMethod;

SELECT chk.CheckName, chk.Problems,
       CASE WHEN chk.Problems = 0 THEN 'OK' ELSE 'CHECK' END AS Result
FROM (
    SELECT 'Appointment booked before customer registered' AS CheckName,
           (SELECT COUNT(*)
              FROM dbo.Appointment a
              JOIN dbo.Customer c ON c.CustomerID = a.CustomerID
             WHERE CAST(a.BookedAt AS DATE) < c.RegistrationDate) AS Problems

    -- Not a CHECK constraint on purpose: a CHECK against the current
    -- time would be brittle. Checking it at test time is safe.
    UNION ALL SELECT 'Appointment booked in the future',
           (SELECT COUNT(*) FROM dbo.Appointment WHERE BookedAt > GETDATE())

    UNION ALL SELECT 'Card already expired when customer registered',
           (SELECT COUNT(*)
              FROM dbo.PaymentMethod p
              JOIN dbo.Customer c ON c.CustomerID = p.CustomerID
             WHERE p.ExpirationDate < c.RegistrationDate)

    UNION ALL SELECT 'Same card stored twice for one customer',
           (SELECT COUNT(*) FROM (
                SELECT CustomerID, CardType,
                       CONVERT(CHAR(4), DECRYPTBYKEY(LastFourDigits)) AS LastFour
                  FROM dbo.PaymentMethod
                 GROUP BY CustomerID, CardType,
                          CONVERT(CHAR(4), DECRYPTBYKEY(LastFourDigits))
                HAVING COUNT(*) > 1) AS d)

    -- NULL means the stored bytes aren't valid ciphertext for this key
    -- (wrong key, corrupted value, or a card saved without ENCRYPTBYKEY).
    UNION ALL SELECT 'Card digits that don''t decrypt',
           (SELECT COUNT(*)
              FROM dbo.PaymentMethod
             WHERE DECRYPTBYKEY(LastFourDigits) IS NULL)

    UNION ALL SELECT 'Phone number shared by multiple customers',
           (SELECT COUNT(*) FROM (
                SELECT PhoneNumber
                  FROM dbo.Customer
                 WHERE PhoneNumber IS NOT NULL
                 GROUP BY PhoneNumber
                HAVING COUNT(*) > 1) AS d)
) AS chk;

CLOSE SYMMETRIC KEY SymKey_PaymentMethod;

-- 3. Schema objects: confirms the current version of each CREATE file
--    was run. A 'CHECK' here usually means someone ran an old copy of a
--    file, or a constraint was added/removed without updating this test.
SELECT s.ObjectType, s.Expected, s.Actual,
       CASE WHEN s.Actual = s.Expected THEN 'OK' ELSE 'CHECK' END AS Result
FROM (
    -- PaymentMethod has 2, not 3: encryption_script.sql drops
    -- CK_PaymentMethod_LastFourDigits, which can't apply to encrypted bytes.
    SELECT 'CHECK constraints (Customer 3, PaymentMethod 2, Appointment 1)' AS ObjectType,
           6 AS Expected,
           (SELECT COUNT(*) FROM sys.check_constraints
             WHERE parent_object_id IN (OBJECT_ID('dbo.Customer'),
                                        OBJECT_ID('dbo.PaymentMethod'),
                                        OBJECT_ID('dbo.Appointment'))) AS Actual

    UNION ALL SELECT 'Foreign keys (PaymentMethod, Appointment -> Customer)', 2,
           (SELECT COUNT(*) FROM sys.foreign_keys
             WHERE parent_object_id IN (OBJECT_ID('dbo.PaymentMethod'),
                                        OBJECT_ID('dbo.Appointment')))

    UNION ALL SELECT 'Unique email index (UQ_Customer_Email)', 1,
           (SELECT COUNT(*) FROM sys.indexes
             WHERE object_id = OBJECT_ID('dbo.Customer')
               AND name = 'UQ_Customer_Email' AND is_unique = 1)

    UNION ALL SELECT 'PaymentMethod.LastFourDigits is encrypted (VARBINARY)', 1,
           (SELECT COUNT(*)
              FROM sys.columns c
              JOIN sys.types ty ON ty.user_type_id = c.user_type_id
             WHERE c.object_id = OBJECT_ID('dbo.PaymentMethod')
               AND c.name = 'LastFourDigits'
               AND ty.name = 'varbinary')
) AS s;

-- 4. Reference for Payment and Notification seeding (not pass/fail):
--    each customer's appointments and stored cards. A Payment's
--    PaymentMethodID should belong to the same customer as its
--    AppointmentID. Customer 12 has no card on file.
SELECT c.CustomerID, c.FirstName, c.LastName,
       (SELECT STRING_AGG(CAST(a.AppointmentID AS VARCHAR(10)), ', ')
          FROM dbo.Appointment a WHERE a.CustomerID = c.CustomerID)     AS AppointmentIDs,
       (SELECT STRING_AGG(CAST(pm.PaymentMethodID AS VARCHAR(10)), ', ')
          FROM dbo.PaymentMethod pm WHERE pm.CustomerID = c.CustomerID) AS PaymentMethodIDs
FROM dbo.Customer c
ORDER BY c.CustomerID;
GO
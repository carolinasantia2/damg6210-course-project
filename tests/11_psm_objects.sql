-- ---------- Tests: P5 objects and requirements (P5-11) ----------
-- Run after all five scripts:
--   create_tables -> insert_script -> encryption_script -> indexes_script -> psm_script
-- Confirms every P5 object exists, and that the assignment's minimums are
-- met. Read-only, so it can run any number of times, in any order with the
-- other tests. Every row should show Result = 'OK'.
--
-- Expected counts are exact (not just the minimums), so an object that was
-- added or lost by accident gets noticed. If you add an object on purpose,
-- update its expected count here.

SELECT r.Requirement, r.Minimum, r.Expected, r.Actual,
       CASE WHEN r.Actual = r.Expected AND r.Actual >= r.Minimum THEN 'OK' ELSE 'CHECK' END AS Result
FROM (
    -- Stored procedures: usp_BookAppointment, usp_CancelAppointment,
    -- usp_CompleteAppointment
    SELECT 'Stored procedures (usp_)' AS Requirement, 3 AS Minimum, 3 AS Expected,
           (SELECT COUNT(*) FROM sys.procedures
             WHERE schema_id = SCHEMA_ID('dbo') AND name LIKE 'usp[_]%') AS Actual

    -- fn_AppointmentTotal, fn_CustomerFullName, fn_CalculateCancellationFee
    UNION ALL SELECT 'User-defined functions (fn_)', 3, 3,
           (SELECT COUNT(*) FROM sys.objects
             WHERE schema_id = SCHEMA_ID('dbo') AND name LIKE 'fn[_]%'
               AND type IN ('FN', 'IF', 'TF'))

    -- vw_AppointmentDetails, vw_RevenueByLocation, vw_CancellationSummary,
    -- vw_StaffUtilization
    UNION ALL SELECT 'Views (vw_)', 3, 4,
           (SELECT COUNT(*) FROM sys.views
             WHERE schema_id = SCHEMA_ID('dbo') AND name LIKE 'vw[_]%')

    -- trg_AppointmentService_StatusAudit, enabled, on AppointmentService
    UNION ALL SELECT 'DML triggers (trg_), enabled', 1, 1,
           (SELECT COUNT(*) FROM sys.triggers
             WHERE name LIKE 'trg[_]%' AND is_disabled = 0
               AND parent_id = OBJECT_ID('dbo.AppointmentService'))

    -- IX_AppointmentService_AppointmentID, IX_Appointment_CustomerID,
    -- IX_Payment_AppointmentID, IX_Staff_LocationID
    UNION ALL SELECT 'Non-clustered indexes (IX_)', 3, 4,
           (SELECT COUNT(*) FROM sys.indexes i
              JOIN sys.tables t ON t.object_id = i.object_id
             WHERE i.name LIKE 'IX[_]%' AND i.type_desc = 'NONCLUSTERED'
               AND t.is_ms_shipped = 0)

    -- Column encryption: the key chain and the encrypted column
    UNION ALL SELECT 'Encryption: database master key', 1, 1,
           (SELECT COUNT(*) FROM sys.symmetric_keys WHERE name = '##MS_DatabaseMasterKey##')

    UNION ALL SELECT 'Encryption: certificate Cert_PaymentMethod', 1, 1,
           (SELECT COUNT(*) FROM sys.certificates WHERE name = 'Cert_PaymentMethod')

    UNION ALL SELECT 'Encryption: symmetric key SymKey_PaymentMethod (AES_256)', 1, 1,
           (SELECT COUNT(*) FROM sys.symmetric_keys
             WHERE name = 'SymKey_PaymentMethod' AND algorithm_desc = 'AES_256')

    UNION ALL SELECT 'Encryption: PaymentMethod.LastFourDigits is VARBINARY', 1, 1,
           (SELECT COUNT(*) FROM sys.columns c
              JOIN sys.types ty ON ty.user_type_id = c.user_type_id
             WHERE c.object_id = OBJECT_ID('dbo.PaymentMethod')
               AND c.name = 'LastFourDigits' AND ty.name = 'varbinary')
) AS r;
GO
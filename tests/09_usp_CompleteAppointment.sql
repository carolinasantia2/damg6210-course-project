-- ---------- Tests: usp_CompleteAppointment (P5-08) ----------
-- Run after the functions and procedures are created. Every row in the
-- results should show Result = 'OK' (or 'SKIP' for the audit check if the
-- P5-04 trigger isn't in this database yet).
--
-- Makes its own bookings with usp_BookAppointment on future slots 36-40,
-- plus 30-31 inside transactions that are rolled back
-- (test 06 uses 27-28, test 08 uses 33 and 35), so it can run before or
-- after them. Run it after tests 01-05 and 07, since it adds rows they
-- count, and only once per fresh rebuild: a second run can't rebook its
-- slots, which are then held by Completed bookings.

SET NOCOUNT ON;

DECLARE @Results TABLE (TestCase VARCHAR(80), Result VARCHAR(5), Detail VARCHAR(300));
DECLARE @PayID INT, @Charged DECIMAL(10,2), @A1 INT, @A2 INT, @A3 INT;

-- ---------- Part 1: complete a booking with a deposit ----------
-- Customer 7 books Isabella's hot stone massage ($140, slot 36) plus the
-- aromatherapy add-on ($15, slot 37) with a $20 deposit on card 8, then
-- completes it on the same card: charged 155 - 20 = 135.
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 7, @ServiceID = 19, @TimeSlotID = 36,
         @AddOnServiceID = 20, @AddOnTimeSlotID = 37,
         @PaymentMethodID = 8, @DepositAmount = 20.00, @AppointmentID = @A1 OUTPUT;

    EXEC dbo.usp_CompleteAppointment @AppointmentID = @A1, @PaymentMethodID = 8,
         @PaymentID = @PayID OUTPUT, @AmountCharged = @Charged OUTPUT;

    INSERT @Results VALUES ('With deposit: completion succeeds', 'OK',
        'AppointmentID ' + CAST(@A1 AS VARCHAR(10)) + ', PaymentID ' + CAST(@PayID AS VARCHAR(10))
        + ', charged ' + CAST(@Charged AS VARCHAR(10)));
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('With deposit: completion succeeds', 'CHECK', ERROR_MESSAGE());
END CATCH

INSERT @Results VALUES ('With deposit: charged total minus deposit (135)',
    CASE WHEN @Charged = 135.00 AND dbo.fn_AppointmentTotal(@A1) - 20.00 = @Charged
         THEN 'OK' ELSE 'CHECK' END, NULL);

INSERT @Results VALUES ('With deposit: exactly one Full Payment, matching outputs',
    CASE WHEN (SELECT COUNT(*) FROM dbo.Payment
                WHERE AppointmentID = @A1 AND Type = 'Full Payment') = 1
          AND EXISTS (SELECT 1 FROM dbo.Payment
                       WHERE PaymentID = @PayID AND AppointmentID = @A1 AND Type = 'Full Payment'
                         AND Status = 'Completed' AND Amount = @Charged AND PaymentMethodID = 8)
         THEN 'OK' ELSE 'CHECK' END, NULL);

INSERT @Results VALUES ('With deposit: both services Completed',
    CASE WHEN (SELECT COUNT(*) FROM dbo.AppointmentService
                WHERE AppointmentID = @A1 AND Status = 'Completed') = 2
          AND NOT EXISTS (SELECT 1 FROM dbo.AppointmentService
                           WHERE AppointmentID = @A1 AND Status <> 'Completed')
         THEN 'OK' ELSE 'CHECK' END, NULL);

-- Only checked if the P5-04 audit table exists in this database.
IF OBJECT_ID('dbo.AppointmentServiceAudit') IS NULL
    INSERT @Results VALUES ('With deposit: trigger logged both status changes', 'SKIP',
        'AppointmentServiceAudit not in this database yet (P5-04)');
ELSE
    INSERT @Results
    SELECT 'With deposit: trigger logged both status changes',
           CASE WHEN COUNT(*) = 2 THEN 'OK' ELSE 'CHECK' END,
           CAST(COUNT(*) AS VARCHAR(10)) + ' audit row(s), expected 2'
      FROM dbo.AppointmentServiceAudit au
      JOIN dbo.AppointmentService aps ON aps.AppointmentServiceID = au.AppointmentServiceID
     WHERE aps.AppointmentID = @A1
       AND au.OldStatus = 'Confirmed' AND au.NewStatus = 'Completed';

-- ---------- Part 2: complete a booking with no deposit, paid in cash ----------
-- Customer 2 books Mia's classic manicure ($25, slot 38) plus the paraffin
-- add-on ($15, slot 39) with no deposit, then pays cash: charged 40.
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 2, @ServiceID = 2, @TimeSlotID = 38,
         @AddOnServiceID = 16, @AddOnTimeSlotID = 39, @AppointmentID = @A2 OUTPUT;

    EXEC dbo.usp_CompleteAppointment @AppointmentID = @A2, @PaymentMethodID = NULL,
         @PaymentID = @PayID OUTPUT, @AmountCharged = @Charged OUTPUT;

    INSERT @Results VALUES ('No deposit: charged the full total (40)',
        CASE WHEN @Charged = 40.00 AND @Charged = dbo.fn_AppointmentTotal(@A2) THEN 'OK' ELSE 'CHECK' END,
        'AppointmentID ' + CAST(@A2 AS VARCHAR(10)) + ', charged ' + CAST(@Charged AS VARCHAR(10)));
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('No deposit: charged the full total (40)', 'CHECK', ERROR_MESSAGE());
END CATCH

INSERT @Results VALUES ('No deposit: one cash Full Payment (no card)',
    CASE WHEN (SELECT COUNT(*) FROM dbo.Payment WHERE AppointmentID = @A2) = 1
          AND EXISTS (SELECT 1 FROM dbo.Payment
                       WHERE PaymentID = @PayID AND AppointmentID = @A2 AND Type = 'Full Payment'
                         AND Status = 'Completed' AND PaymentMethodID IS NULL)
         THEN 'OK' ELSE 'CHECK' END, NULL);

-- ---------- Part 3: error cases change nothing ----------
-- Customer 2 also books Mia's gel pedicure (slot 40) and leaves it Confirmed,
-- so the wrong-card case is rejected by the card check, not a status check.
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 2, @ServiceID = 15, @TimeSlotID = 40,
         @AppointmentID = @A3 OUTPUT;
    INSERT @Results VALUES ('Setup: booking for the wrong-card case (slot 40)', 'OK',
        'AppointmentID ' + CAST(@A3 AS VARCHAR(10)));
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Setup: booking for the wrong-card case (slot 40)', 'CHECK', ERROR_MESSAGE());
END CATCH

DECLARE @Pays     INT = (SELECT COUNT(*) FROM dbo.Payment),
        @SvcDone  INT = (SELECT COUNT(*) FROM dbo.AppointmentService WHERE Status = 'Completed'),
        @SvcConf  INT = (SELECT COUNT(*) FROM dbo.AppointmentService WHERE Status = 'Confirmed'),
        @Audits   INT = 0,
        @Audits2  INT = 0;

-- The audit table is only referenced inside IF, so this file still runs
-- when P5-04 isn't in the database yet.
IF OBJECT_ID('dbo.AppointmentServiceAudit') IS NOT NULL
    SELECT @Audits = COUNT(*) FROM dbo.AppointmentServiceAudit;

BEGIN TRY
    EXEC dbo.usp_CompleteAppointment @AppointmentID = @A1,
         @PaymentID = @PayID OUTPUT, @AmountCharged = @Charged OUTPUT;
    INSERT @Results VALUES ('Completing the same appointment twice is rejected', 'CHECK', 'Completion was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Completing the same appointment twice is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%no confirmed services%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

BEGIN TRY
    EXEC dbo.usp_CompleteAppointment @AppointmentID = 1,
         @PaymentID = @PayID OUTPUT, @AmountCharged = @Charged OUTPUT;
    INSERT @Results VALUES ('Cancelled appointment (seed 1) is rejected', 'CHECK', 'Completion was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Cancelled appointment (seed 1) is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%Cancelled appointments%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

BEGIN TRY
    EXEC dbo.usp_CompleteAppointment @AppointmentID = 99999,
         @PaymentID = @PayID OUTPUT, @AmountCharged = @Charged OUTPUT;
    INSERT @Results VALUES ('Unknown appointment is rejected', 'CHECK', 'Completion was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Unknown appointment is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%does not exist%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

BEGIN TRY
    EXEC dbo.usp_CompleteAppointment @AppointmentID = @A3, @PaymentMethodID = 1,
         @PaymentID = @PayID OUTPUT, @AmountCharged = @Charged OUTPUT;
    INSERT @Results VALUES ('Another customer''s card is rejected', 'CHECK', 'Completion was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Another customer''s card is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%does not belong%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

-- Mixed statuses can't come from the three procedures, so these two cases
-- set them up by hand inside a transaction. The procedure's rollback undoes
-- the setup too, which the "changed nothing" check below confirms.
-- Customer 1: Ava's women's haircut (slot 30) + deep conditioning add-on (slot 31).
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.usp_BookAppointment @CustomerID = 1, @ServiceID = 1, @TimeSlotID = 30,
         @AddOnServiceID = 12, @AddOnTimeSlotID = 31, @AppointmentID = @A3 OUTPUT;
    UPDATE dbo.AppointmentService SET Status = 'Waitlisted'
     WHERE AppointmentID = @A3 AND ParentAppointmentServiceID IS NOT NULL;
    EXEC dbo.usp_CompleteAppointment @AppointmentID = @A3,
         @PaymentID = @PayID OUTPUT, @AmountCharged = @Charged OUTPUT;
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT @Results VALUES ('Waitlisted add-on is rejected (not charged)', 'CHECK', 'Completion was accepted');
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT @Results VALUES ('Waitlisted add-on is rejected (not charged)',
        CASE WHEN ERROR_MESSAGE() LIKE '%must be Confirmed%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.usp_BookAppointment @CustomerID = 1, @ServiceID = 1, @TimeSlotID = 30,
         @AddOnServiceID = 12, @AddOnTimeSlotID = 31, @AppointmentID = @A3 OUTPUT;
    UPDATE dbo.AppointmentService SET Status = 'Completed'
     WHERE AppointmentID = @A3 AND ParentAppointmentServiceID IS NULL;
    EXEC dbo.usp_CompleteAppointment @AppointmentID = @A3,
         @PaymentID = @PayID OUTPUT, @AmountCharged = @Charged OUTPUT;
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT @Results VALUES ('Partly completed appointment is rejected (no double charge)', 'CHECK', 'Completion was accepted');
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT @Results VALUES ('Partly completed appointment is rejected (no double charge)',
        CASE WHEN ERROR_MESSAGE() LIKE '%must be Confirmed%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

IF OBJECT_ID('dbo.AppointmentServiceAudit') IS NOT NULL
    SELECT @Audits2 = COUNT(*) FROM dbo.AppointmentServiceAudit;

INSERT @Results VALUES ('Rejected completions changed nothing',
    CASE WHEN (SELECT COUNT(*) FROM dbo.Payment) = @Pays
          AND (SELECT COUNT(*) FROM dbo.AppointmentService WHERE Status = 'Completed') = @SvcDone
          AND (SELECT COUNT(*) FROM dbo.AppointmentService WHERE Status = 'Confirmed') = @SvcConf
          AND @Audits2 = @Audits
         THEN 'OK' ELSE 'CHECK' END, NULL);

SELECT TestCase, Result, Detail FROM @Results;

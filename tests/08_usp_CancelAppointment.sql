-- ---------- Tests: fn_CalculateCancellationFee + usp_CancelAppointment (P5-07) ----------
-- Run after the functions and procedures are created. Every row in the
-- results should show Result = 'OK' (or 'SKIP' for the audit check if the
-- P5-04 trigger isn't in this database yet).
--
-- Makes its own bookings with usp_BookAppointment on future slots 33 and
-- 35 (test 06 uses 27 and 28), so it can run before or after test 06.
-- Run it after tests 01-05 and 07, since it adds rows they count, and only
-- once per fresh rebuild: its last step rebooks slot 33, so a second run
-- can't book that slot in Part 3.

SET NOCOUNT ON;

DECLARE @Results TABLE (TestCase VARCHAR(80), Result VARCHAR(5), Detail VARCHAR(300));
DECLARE @Fee DECIMAL(10,2), @Refund DECIMAL(10,2), @A1 INT, @A2 INT, @A3 INT;

-- ---------- Part 1: the fee function against the seed ----------
-- Each call uses the seeded CancelledAt and CancelledBy for that appointment.
INSERT @Results
SELECT 'Fee for appointment ' + CAST(c.AppointmentID AS VARCHAR(10)) + ' = ' + CAST(x.Expected AS VARCHAR(10)),
       CASE WHEN dbo.fn_CalculateCancellationFee(c.AppointmentID, c.CancelledAt, c.CancelledBy) = x.Expected
            THEN 'OK' ELSE 'CHECK' END,
       x.Why + ' Got ' + CAST(dbo.fn_CalculateCancellationFee(c.AppointmentID, c.CancelledAt, c.CancelledBy) AS VARCHAR(10))
FROM dbo.Cancellation c
JOIN (VALUES (3, 10.00, 'Late cancellation: policy fee.'),
             (7, 25.00, 'Late cancellation: fee capped at the deposit.'),
             (1,  0.00, 'Enough notice: no fee.'),
             (9,  0.00, 'Cancelled by the business: no fee.')) AS x (AppointmentID, Expected, Why)
  ON x.AppointmentID = c.AppointmentID;

-- ---------- Part 2: invalid cancellations ----------
DECLARE @Cancels INT = (SELECT COUNT(*) FROM dbo.Cancellation),
        @Notes   INT = (SELECT COUNT(*) FROM dbo.Notification),
        @Refunds INT = (SELECT COUNT(*) FROM dbo.Payment WHERE Status = 'Refunded'),
        @SvcCanc INT = (SELECT COUNT(*) FROM dbo.AppointmentService WHERE Status = 'Cancelled');

BEGIN TRY
    EXEC dbo.usp_CancelAppointment @AppointmentID = 4, @CancelledBy = 'Salon',
         @FeeCharged = @Fee OUTPUT, @RefundAmount = @Refund OUTPUT;
    INSERT @Results VALUES ('Invalid CancelledBy is rejected', 'CHECK', 'Cancellation was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Invalid CancelledBy is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%Customer or Business%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

BEGIN TRY
    EXEC dbo.usp_CancelAppointment @AppointmentID = 99999, @CancelledBy = 'Customer',
         @FeeCharged = @Fee OUTPUT, @RefundAmount = @Refund OUTPUT;
    INSERT @Results VALUES ('Unknown appointment is rejected', 'CHECK', 'Cancellation was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Unknown appointment is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%does not exist%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

BEGIN TRY
    EXEC dbo.usp_CancelAppointment @AppointmentID = 1, @CancelledBy = 'Customer',
         @FeeCharged = @Fee OUTPUT, @RefundAmount = @Refund OUTPUT;
    INSERT @Results VALUES ('Already-cancelled appointment is rejected', 'CHECK', 'Cancellation was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Already-cancelled appointment is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%already cancelled%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

BEGIN TRY
    EXEC dbo.usp_CancelAppointment @AppointmentID = 2, @CancelledBy = 'Customer',
         @FeeCharged = @Fee OUTPUT, @RefundAmount = @Refund OUTPUT;
    INSERT @Results VALUES ('Completed appointment is rejected', 'CHECK', 'Cancellation was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Completed appointment is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%Completed appointments%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

INSERT @Results VALUES ('Rejected cancellations changed nothing',
    CASE WHEN (SELECT COUNT(*) FROM dbo.Cancellation)                                  = @Cancels
          AND (SELECT COUNT(*) FROM dbo.Notification)                                  = @Notes
          AND (SELECT COUNT(*) FROM dbo.Payment WHERE Status = 'Refunded')             = @Refunds
          AND (SELECT COUNT(*) FROM dbo.AppointmentService WHERE Status = 'Cancelled') = @SvcCanc
         THEN 'OK' ELSE 'CHECK' END, NULL);

-- ---------- Part 3: cancel a booking with a deposit ----------
-- Customer 5 (prefers SMS) books Leo's haircut & beard trim (slot 33) with
-- a $20 deposit on her card, then cancels months ahead: no fee, full refund.
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 5, @ServiceID = 5, @TimeSlotID = 33,
         @PaymentMethodID = 6, @DepositAmount = 20.00, @AppointmentID = @A1 OUTPUT;

    EXEC dbo.usp_CancelAppointment @AppointmentID = @A1, @CancelledBy = 'Customer',
         @Reason = 'Schedule conflict', @FeeCharged = @Fee OUTPUT, @RefundAmount = @Refund OUTPUT;

    INSERT @Results VALUES ('With deposit: cancellation succeeds', 'OK',
        'AppointmentID ' + CAST(@A1 AS VARCHAR(10)) + ', fee ' + CAST(@Fee AS VARCHAR(10))
        + ', refund ' + CAST(@Refund AS VARCHAR(10)));
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('With deposit: cancellation succeeds', 'CHECK', ERROR_MESSAGE());
END CATCH

INSERT @Results VALUES ('With deposit: outputs are fee 0, refund 20',
    CASE WHEN @Fee = 0 AND @Refund = 20 THEN 'OK' ELSE 'CHECK' END, NULL);

INSERT @Results VALUES ('With deposit: Cancellation row matches outputs',
    CASE WHEN EXISTS (SELECT 1 FROM dbo.Cancellation
                       WHERE AppointmentID = @A1 AND CancelledBy = 'Customer'
                         AND FeeCharged = 0 AND RefundAmount = 20)
         THEN 'OK' ELSE 'CHECK' END, NULL);

INSERT @Results VALUES ('With deposit: all services Cancelled',
    CASE WHEN NOT EXISTS (SELECT 1 FROM dbo.AppointmentService
                           WHERE AppointmentID = @A1 AND Status <> 'Cancelled')
          AND EXISTS (SELECT 1 FROM dbo.AppointmentService WHERE AppointmentID = @A1)
         THEN 'OK' ELSE 'CHECK' END, NULL);

INSERT @Results VALUES ('With deposit: deposit marked Refunded',
    CASE WHEN EXISTS (SELECT 1 FROM dbo.Payment
                       WHERE AppointmentID = @A1 AND Type = 'Deposit' AND Status = 'Refunded')
         THEN 'OK' ELSE 'CHECK' END, NULL);

INSERT @Results VALUES ('With deposit: Cancellation notice sent by SMS',
    CASE WHEN EXISTS (SELECT 1 FROM dbo.Notification
                       WHERE AppointmentID = @A1 AND Type = 'Cancellation' AND DeliveryMethod = 'SMS')
         THEN 'OK' ELSE 'CHECK' END, NULL);

-- Only checked if the P5-04 audit table exists in this database.
IF OBJECT_ID('dbo.AppointmentServiceAudit') IS NULL
    INSERT @Results VALUES ('With deposit: trigger logged the status change', 'SKIP',
        'AppointmentServiceAudit not in this database yet (P5-04)');
ELSE
    INSERT @Results
    SELECT 'With deposit: trigger logged the status change',
           CASE WHEN COUNT(*) = 1 THEN 'OK' ELSE 'CHECK' END,
           CAST(COUNT(*) AS VARCHAR(10)) + ' audit row(s), expected 1'
      FROM dbo.AppointmentServiceAudit au
      JOIN dbo.AppointmentService aps ON aps.AppointmentServiceID = au.AppointmentServiceID
     WHERE aps.AppointmentID = @A1
       AND au.OldStatus = 'Confirmed' AND au.NewStatus = 'Cancelled';

-- ---------- Part 4: cancel a booking with no deposit ----------
-- Customer 7 books Isabella's Swedish massage (slot 35) with no deposit;
-- the business cancels: fee 0, refund 0, no payment rows.
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 7, @ServiceID = 7, @TimeSlotID = 35,
         @AppointmentID = @A2 OUTPUT;

    EXEC dbo.usp_CancelAppointment @AppointmentID = @A2, @CancelledBy = 'Business',
         @Reason = 'Therapist unavailable', @FeeCharged = @Fee OUTPUT, @RefundAmount = @Refund OUTPUT;

    INSERT @Results VALUES ('No deposit: fee 0, refund 0',
        CASE WHEN @Fee = 0 AND @Refund = 0 THEN 'OK' ELSE 'CHECK' END,
        'AppointmentID ' + CAST(@A2 AS VARCHAR(10)));
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('No deposit: fee 0, refund 0', 'CHECK', ERROR_MESSAGE());
END CATCH

INSERT @Results VALUES ('No deposit: no payment rows',
    CASE WHEN NOT EXISTS (SELECT 1 FROM dbo.Payment WHERE AppointmentID = @A2)
         THEN 'OK' ELSE 'CHECK' END, NULL);

-- ---------- Part 5: after a cancellation ----------
BEGIN TRY
    EXEC dbo.usp_CancelAppointment @AppointmentID = @A1, @CancelledBy = 'Customer',
         @FeeCharged = @Fee OUTPUT, @RefundAmount = @Refund OUTPUT;
    INSERT @Results VALUES ('Cancelling the same appointment twice is rejected', 'CHECK', 'Cancellation was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Cancelling the same appointment twice is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%already cancelled%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

-- A cancelled slot is free again (the filtered unique index ignores
-- cancelled rows), so another customer can book it.
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 8, @ServiceID = 5, @TimeSlotID = 33,
         @AppointmentID = @A3 OUTPUT;
    INSERT @Results VALUES ('Cancelled slot can be booked again', 'OK',
        'New AppointmentID = ' + CAST(@A3 AS VARCHAR(10)));
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Cancelled slot can be booked again', 'CHECK', ERROR_MESSAGE());
END CATCH

SELECT TestCase, Result, Detail FROM @Results;
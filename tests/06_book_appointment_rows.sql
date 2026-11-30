-- ---------- Tests: usp_BookAppointment (P5-06) ----------
-- Run on a FRESH rebuild (create -> insert -> encryption -> the procedure),
-- because it books future slots 27 and 28. Running it twice fails the
-- valid-booking case, since those slots are then taken.
-- Every row in the results should show Result = 'OK'.
--
-- Error cases run first and must each be rejected for the right reason
-- (checked by message) without leaving any rows behind. Then one valid
-- booking must create exactly the expected rows.

SET NOCOUNT ON;

DECLARE @Results TABLE (TestCase VARCHAR(80), Result VARCHAR(5), Detail VARCHAR(300));
DECLARE @NewID INT;
DECLARE @Appts INT = (SELECT COUNT(*) FROM dbo.Appointment),
        @Svcs  INT = (SELECT COUNT(*) FROM dbo.AppointmentService),
        @Pays  INT = (SELECT COUNT(*) FROM dbo.Payment),
        @Notes INT = (SELECT COUNT(*) FROM dbo.Notification);

-- 1. Past slot: slot 3 (Ava's blowout, Feb 2025)
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 1, @ServiceID = 11, @TimeSlotID = 3,
                                 @AppointmentID = @NewID OUTPUT;
    INSERT @Results VALUES ('Past slot is rejected', 'CHECK', 'Booking was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Past slot is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%in the past%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

-- 2. Staff doesn't perform the service: Women's Haircut (60 min) in Priya's
--    60-minute facial slot, so only the staff check can catch it.
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 3, @ServiceID = 1, @TimeSlotID = 29,
                                 @AppointmentID = @NewID OUTPUT;
    INSERT @Results VALUES ('Wrong staff for service is rejected', 'CHECK', 'Booking was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Wrong staff for service is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%does not perform%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

-- 3. Slot length mismatch: LED therapy (20 min) in a 60-minute slot
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 3, @ServiceID = 22, @TimeSlotID = 29,
                                 @AppointmentID = @NewID OUTPUT;
    INSERT @Results VALUES ('Slot length mismatch is rejected', 'CHECK', 'Booking was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Slot length mismatch is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%does not match%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

-- 4. Someone else's card: customer 3 with card 1 (customer 1's)
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 3, @ServiceID = 3, @TimeSlotID = 29,
                                 @PaymentMethodID = 1, @DepositAmount = 20.00,
                                 @AppointmentID = @NewID OUTPUT;
    INSERT @Results VALUES ('Another customer''s card is rejected', 'CHECK', 'Booking was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Another customer''s card is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%does not belong%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

-- 5. Add-on before the core service ends: blowout at 11:00 (slot 32) with a
--    deep conditioning add-on at 10:00 (slot 31)
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 1, @ServiceID = 11, @TimeSlotID = 32,
                                 @AddOnServiceID = 12, @AddOnTimeSlotID = 31,
                                 @AppointmentID = @NewID OUTPUT;
    INSERT @Results VALUES ('Add-on before core ends is rejected', 'CHECK', 'Booking was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Add-on before core ends is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%start after%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

-- 6. Deposit larger than the total: $200 on a $120 facial
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 3, @ServiceID = 3, @TimeSlotID = 29,
                                 @PaymentMethodID = 4, @DepositAmount = 200.00,
                                 @AppointmentID = @NewID OUTPUT;
    INSERT @Results VALUES ('Deposit over the total is rejected', 'CHECK', 'Booking was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Deposit over the total is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%Deposit must be%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

-- No failed booking may leave rows behind.
INSERT @Results VALUES ('Failed bookings left no rows',
    CASE WHEN (SELECT COUNT(*) FROM dbo.Appointment)        = @Appts
          AND (SELECT COUNT(*) FROM dbo.AppointmentService) = @Svcs
          AND (SELECT COUNT(*) FROM dbo.Payment)            = @Pays
          AND (SELECT COUNT(*) FROM dbo.Notification)       = @Notes
         THEN 'OK' ELSE 'CHECK' END, NULL);

-- 7. Valid booking: Sofia (customer 3), facial (slot 27) + LED add-on
--    (slot 28) at Serenity, $30 deposit on her own card (4).
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 3, @ServiceID = 3, @TimeSlotID = 27,
                                 @AddOnServiceID = 22, @AddOnTimeSlotID = 28,
                                 @PaymentMethodID = 4, @DepositAmount = 30.00,
                                 @AppointmentID = @NewID OUTPUT;
    INSERT @Results VALUES ('Valid booking succeeds', 'OK',
        'New AppointmentID = ' + CAST(@NewID AS VARCHAR(10)));
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Valid booking succeeds', 'CHECK', ERROR_MESSAGE());
END CATCH

INSERT @Results VALUES ('Valid booking created exactly 1/2/1/1 rows',
    CASE WHEN (SELECT COUNT(*) FROM dbo.Appointment)        = @Appts + 1
          AND (SELECT COUNT(*) FROM dbo.AppointmentService) = @Svcs + 2
          AND (SELECT COUNT(*) FROM dbo.Payment)            = @Pays + 1
          AND (SELECT COUNT(*) FROM dbo.Notification)       = @Notes + 1
         THEN 'OK' ELSE 'CHECK' END,
    'Appointment / AppointmentService / Payment / Notification');

INSERT @Results VALUES ('Add-on row points to the core row',
    CASE WHEN EXISTS (SELECT 1
                        FROM dbo.AppointmentService ch
                        JOIN dbo.AppointmentService par
                          ON par.AppointmentServiceID = ch.ParentAppointmentServiceID
                       WHERE ch.AppointmentID = @NewID
                         AND par.AppointmentID = @NewID
                         AND ch.ServiceID = 22 AND par.ServiceID = 3
                         AND ch.Status = 'Confirmed' AND par.Status = 'Confirmed')
         THEN 'OK' ELSE 'CHECK' END, NULL);

INSERT @Results VALUES ('Confirmation sent by preferred contact (Email)',
    CASE WHEN EXISTS (SELECT 1 FROM dbo.Notification
                       WHERE AppointmentID = @NewID
                         AND Type = 'Confirmation' AND DeliveryMethod = 'Email')
         THEN 'OK' ELSE 'CHECK' END, NULL);

-- 8. Same slot again, by another customer: must be rejected as taken
BEGIN TRY
    EXEC dbo.usp_BookAppointment @CustomerID = 5, @ServiceID = 3, @TimeSlotID = 27,
                                 @AppointmentID = @NewID OUTPUT;
    INSERT @Results VALUES ('Taken slot is rejected', 'CHECK', 'Booking was accepted');
END TRY
BEGIN CATCH
    INSERT @Results VALUES ('Taken slot is rejected',
        CASE WHEN ERROR_MESSAGE() LIKE '%already booked%' THEN 'OK' ELSE 'CHECK' END, ERROR_MESSAGE());
END CATCH

SELECT TestCase, Result, Detail FROM @Results;
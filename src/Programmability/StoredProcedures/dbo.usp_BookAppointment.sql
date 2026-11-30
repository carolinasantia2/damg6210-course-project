-- usp_BookAppointment: books a new appointment for a customer, with one core
-- service, an optional add-on, an optional deposit, and a confirmation
-- notification, all in one transaction.
--
-- Inputs:
--   @CustomerID, @ServiceID, @TimeSlotID   the core service and its slot
--   @AddOnServiceID, @AddOnTimeSlotID       optional add-on (give both or neither)
--   @PaymentMethodID                        optional stored card for the deposit
--                                           (NULL with a deposit = paid in cash)
--   @DepositAmount                          optional deposit, > 0 and <= the total
-- Output:
--   @AppointmentID                          the new appointment's ID
--
-- Every rule is checked before anything is inserted. Any failure raises an
-- error (50001-50024) and rolls back, so a failed booking leaves no rows.
-- The filtered unique index UQ_AppointmentService_TimeSlotID is the final
-- guard against two bookings holding the same slot.
--
-- This is the template for usp_CancelAppointment and usp_CompleteAppointment:
-- same SET options, same TRY / TRAN / COMMIT, same CATCH.
CREATE OR ALTER PROCEDURE dbo.usp_BookAppointment
    @CustomerID       INT,
    @ServiceID        INT,
    @TimeSlotID       INT,
    @AddOnServiceID   INT           = NULL,
    @AddOnTimeSlotID  INT           = NULL,
    @PaymentMethodID  INT           = NULL,
    @DepositAmount    DECIMAL(10,2) = NULL,
    @AppointmentID    INT           OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;   -- any runtime error dooms the transaction

    DECLARE @StaffID          INT,
            @LocationID       INT,
            @SlotDate         DATE,
            @SlotStart        DATETIME,
            @SlotEndTime      TIME,
            @SlotMinutes      INT,
            @Duration         INT,
            @Price            DECIMAL(10,2),
            @AddOnStaffID     INT,
            @AddOnLocationID  INT,
            @AddOnSlotDate    DATE,
            @AddOnStartTime   TIME,
            @AddOnSlotMinutes INT,
            @AddOnDuration    INT,
            @AddOnPrice       DECIMAL(10,2) = 0,
            @PreferredContact VARCHAR(20),
            @CoreRowID        INT;

    BEGIN TRY
        BEGIN TRAN;

        -- ---------- Parameters that must come in pairs ----------
        IF (@AddOnServiceID IS NULL AND @AddOnTimeSlotID IS NOT NULL)
           OR (@AddOnServiceID IS NOT NULL AND @AddOnTimeSlotID IS NULL)
            THROW 50001, 'Add-on service and add-on time slot must be given together.', 1;

        IF @PaymentMethodID IS NOT NULL AND @DepositAmount IS NULL
            THROW 50002, 'A payment method was given without a deposit amount.', 1;

        -- ---------- Customer ----------
        SELECT @PreferredContact = CustomerPreferredContact
          FROM dbo.Customer
         WHERE CustomerID = @CustomerID;

        IF @PreferredContact IS NULL
            THROW 50003, 'Customer does not exist.', 1;

        -- ---------- Core service and slot ----------
        SELECT @StaffID     = sa.StaffID,
               @LocationID  = st.LocationID,
               @SlotDate    = ts.Date,
               @SlotStart   = CAST(ts.Date AS DATETIME) + CAST(ts.StartTime AS DATETIME),
               @SlotEndTime = ts.EndTime,
               @SlotMinutes = DATEDIFF(MINUTE, ts.StartTime, ts.EndTime)
          FROM dbo.TimeSlot ts
          JOIN dbo.StaffAvailability sa ON sa.StaffAvailabilityID = ts.StaffAvailabilityID
          JOIN dbo.Staff st             ON st.StaffID = sa.StaffID
         WHERE ts.TimeSlotID = @TimeSlotID;

        IF @StaffID IS NULL
            THROW 50004, 'Time slot does not exist.', 1;

        IF @SlotStart <= GETDATE()
            THROW 50005, 'Time slot is in the past.', 1;

        -- UPDLOCK + HOLDLOCK keep another booking from taking the slot
        -- between this check and the insert below.
        IF EXISTS (SELECT 1
                     FROM dbo.AppointmentService WITH (UPDLOCK, HOLDLOCK)
                    WHERE TimeSlotID = @TimeSlotID
                      AND Status IN ('Confirmed', 'Completed'))
            THROW 50006, 'Time slot is already booked.', 1;

        SELECT @Duration = EstimatedDuration, @Price = Price
          FROM dbo.Service
         WHERE ServiceID = @ServiceID;

        IF @Duration IS NULL
            THROW 50007, 'Service does not exist.', 1;

        IF @Duration <> @SlotMinutes
            THROW 50008, 'Time slot length does not match the service duration.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.StaffService
                        WHERE StaffID = @StaffID AND ServiceID = @ServiceID)
            THROW 50009, 'The slot''s staff member does not perform this service.', 1;

        -- ---------- Optional add-on ----------
        IF @AddOnServiceID IS NOT NULL
        BEGIN
            SELECT @AddOnStaffID     = sa.StaffID,
                   @AddOnLocationID  = st.LocationID,
                   @AddOnSlotDate    = ts.Date,
                   @AddOnStartTime   = ts.StartTime,
                   @AddOnSlotMinutes = DATEDIFF(MINUTE, ts.StartTime, ts.EndTime)
              FROM dbo.TimeSlot ts
              JOIN dbo.StaffAvailability sa ON sa.StaffAvailabilityID = ts.StaffAvailabilityID
              JOIN dbo.Staff st             ON st.StaffID = sa.StaffID
             WHERE ts.TimeSlotID = @AddOnTimeSlotID;

            IF @AddOnStaffID IS NULL
                THROW 50014, 'Add-on time slot does not exist.', 1;

            IF @AddOnSlotDate <> @SlotDate OR @AddOnStartTime < @SlotEndTime
                THROW 50015, 'Add-on slot must be on the same day and start after the core service ends.', 1;

            IF @AddOnLocationID <> @LocationID
                THROW 50016, 'Add-on slot must be at the same location as the core service.', 1;

            IF EXISTS (SELECT 1
                         FROM dbo.AppointmentService WITH (UPDLOCK, HOLDLOCK)
                        WHERE TimeSlotID = @AddOnTimeSlotID
                          AND Status IN ('Confirmed', 'Completed'))
                THROW 50017, 'Add-on time slot is already booked.', 1;

            SELECT @AddOnDuration = EstimatedDuration, @AddOnPrice = Price
              FROM dbo.Service
             WHERE ServiceID = @AddOnServiceID;

            IF @AddOnDuration IS NULL
                THROW 50018, 'Add-on service does not exist.', 1;

            IF @AddOnDuration <> @AddOnSlotMinutes
                THROW 50019, 'Add-on time slot length does not match the add-on service duration.', 1;

            IF NOT EXISTS (SELECT 1 FROM dbo.StaffService
                            WHERE StaffID = @AddOnStaffID AND ServiceID = @AddOnServiceID)
                THROW 50020, 'The add-on slot''s staff member does not perform the add-on service.', 1;
        END

        -- ---------- Optional deposit ----------
        IF @PaymentMethodID IS NOT NULL
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM dbo.PaymentMethod
                            WHERE PaymentMethodID = @PaymentMethodID
                              AND CustomerID = @CustomerID)
                THROW 50021, 'Payment method does not belong to this customer.', 1;

            IF EXISTS (SELECT 1 FROM dbo.PaymentMethod
                        WHERE PaymentMethodID = @PaymentMethodID
                          AND ExpirationDate < CAST(GETDATE() AS DATE))
                THROW 50022, 'Payment method has expired.', 1;
        END

        IF @DepositAmount IS NOT NULL
           AND (@DepositAmount <= 0 OR @DepositAmount > @Price + @AddOnPrice)
            THROW 50023, 'Deposit must be greater than 0 and no more than the appointment total.', 1;

        -- ---------- All checks passed: insert ----------
        INSERT INTO dbo.Appointment (CustomerID, BookedAt)
        VALUES (@CustomerID, GETDATE());
        SET @AppointmentID = SCOPE_IDENTITY();

        INSERT INTO dbo.AppointmentService
            (AppointmentID, ServiceID, ParentAppointmentServiceID, TimeSlotID, StaffID, Status)
        VALUES (@AppointmentID, @ServiceID, NULL, @TimeSlotID, @StaffID, 'Confirmed');
        SET @CoreRowID = SCOPE_IDENTITY();

        IF @AddOnServiceID IS NOT NULL
            INSERT INTO dbo.AppointmentService
                (AppointmentID, ServiceID, ParentAppointmentServiceID, TimeSlotID, StaffID, Status)
            VALUES (@AppointmentID, @AddOnServiceID, @CoreRowID, @AddOnTimeSlotID, @AddOnStaffID, 'Confirmed');

        IF @DepositAmount IS NOT NULL
            INSERT INTO dbo.Payment (AppointmentID, PaymentMethodID, Amount, Status, ChargedAt, Type)
            VALUES (@AppointmentID, @PaymentMethodID, @DepositAmount, 'Completed', GETDATE(), 'Deposit');

        INSERT INTO dbo.Notification (CustomerID, AppointmentID, Type, SentAt, DeliveryMethod)
        VALUES (@CustomerID, @AppointmentID, 'Confirmation', GETDATE(), @PreferredContact);

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @AppointmentID = NULL;
        THROW;   -- re-raise the original error to the caller
    END CATCH
END;
GO

-- Example (Sofia books a facial + LED add-on at Serenity, $30 deposit):
-- DECLARE @NewID INT;
-- EXEC dbo.usp_BookAppointment
--      @CustomerID = 3, @ServiceID = 3, @TimeSlotID = 27,
--      @AddOnServiceID = 22, @AddOnTimeSlotID = 28,
--      @PaymentMethodID = 4, @DepositAmount = 30.00,
--      @AppointmentID = @NewID OUTPUT;
-- SELECT @NewID AS NewAppointmentID;
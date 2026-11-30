-- usp_CancelAppointment: cancels an upcoming appointment in one
-- transaction: records the cancellation with the policy fee, cancels all
-- of its services, refunds the deposit if money goes back, and notifies
-- the customer.
--
-- Inputs:
--   @AppointmentID   the appointment to cancel
--   @CancelledBy     'Customer' or 'Business'
--   @Reason          optional
-- Outputs:
--   @FeeCharged      from dbo.fn_CalculateCancellationFee
--   @RefundAmount    amount paid minus the fee
--
-- Every rule is checked before anything changes. Any failure raises an
-- error (50031-50036) and rolls back. The UNIQUE constraint on
-- Cancellation.AppointmentID is the final guard against cancelling twice.
-- Status changes are logged by trg_AppointmentService_StatusAudit (P5-04).
--
-- Same structure as usp_BookAppointment: same SET options, same
-- TRY / TRAN / COMMIT, same CATCH.
CREATE OR ALTER PROCEDURE dbo.usp_CancelAppointment
    @AppointmentID  INT,
    @CancelledBy    VARCHAR(50),
    @Reason         VARCHAR(255)  = NULL,
    @FeeCharged     DECIMAL(10,2) OUTPUT,
    @RefundAmount   DECIMAL(10,2) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;   -- any runtime error dooms the transaction

    DECLARE @CustomerID       INT,
            @PreferredContact VARCHAR(20),
            @SlotStart        DATETIME,
            @Now              DATETIME = GETDATE(),
            @Paid             DECIMAL(10,2);

    BEGIN TRY
        BEGIN TRAN;

        -- ---------- Validations ----------
        IF @CancelledBy IS NULL OR @CancelledBy NOT IN ('Customer', 'Business')
            THROW 50031, 'CancelledBy must be Customer or Business.', 1;

        -- UPDLOCK + HOLDLOCK keep two cancellations of the same appointment
        -- from both passing the checks below.
        SELECT @CustomerID       = a.CustomerID,
               @PreferredContact = c.CustomerPreferredContact
          FROM dbo.Appointment a WITH (UPDLOCK, HOLDLOCK)
          JOIN dbo.Customer c ON c.CustomerID = a.CustomerID
         WHERE a.AppointmentID = @AppointmentID;

        IF @CustomerID IS NULL
            THROW 50032, 'Appointment does not exist.', 1;

        IF EXISTS (SELECT 1 FROM dbo.Cancellation WHERE AppointmentID = @AppointmentID)
            THROW 50033, 'Appointment is already cancelled.', 1;

        IF EXISTS (SELECT 1 FROM dbo.AppointmentService
                    WHERE AppointmentID = @AppointmentID AND Status = 'Completed')
            THROW 50034, 'Completed appointments cannot be cancelled.', 1;

        SELECT @SlotStart = CAST(ts.Date AS DATETIME) + CAST(ts.StartTime AS DATETIME)
          FROM dbo.AppointmentService aps
          JOIN dbo.TimeSlot ts ON ts.TimeSlotID = aps.TimeSlotID
         WHERE aps.AppointmentID = @AppointmentID
           AND aps.ParentAppointmentServiceID IS NULL;

        IF @SlotStart IS NULL
            THROW 50035, 'Appointment has no core service to cancel.', 1;

        IF @Now >= @SlotStart
            THROW 50036, 'Appointment cannot be cancelled after it has started.', 1;

        -- ---------- Money ----------
        -- A not-yet-completed appointment can only have deposits.
        SELECT @Paid = ISNULL(SUM(Amount), 0)
          FROM dbo.Payment
         WHERE AppointmentID = @AppointmentID
           AND Status = 'Completed';

        SET @FeeCharged   = dbo.fn_CalculateCancellationFee(@AppointmentID, @Now, @CancelledBy);
        SET @RefundAmount = @Paid - @FeeCharged;

        -- ---------- All checks passed: apply ----------
        INSERT INTO dbo.Cancellation
            (AppointmentID, CancelledAt, CancelledBy, Reason, FeeCharged, RefundAmount)
        VALUES (@AppointmentID, @Now, @CancelledBy, @Reason, @FeeCharged, @RefundAmount);

        UPDATE dbo.AppointmentService
           SET Status = 'Cancelled'
         WHERE AppointmentID = @AppointmentID
           AND Status <> 'Cancelled';

        -- Money goes back: the deposit is marked Refunded. If the whole
        -- deposit is kept as the fee, it stays Completed.
        IF @RefundAmount > 0
            UPDATE dbo.Payment
               SET Status = 'Refunded'
             WHERE AppointmentID = @AppointmentID
               AND Type = 'Deposit'
               AND Status = 'Completed';

        INSERT INTO dbo.Notification (CustomerID, AppointmentID, Type, SentAt, DeliveryMethod)
        VALUES (@CustomerID, @AppointmentID, 'Cancellation', @Now, @PreferredContact);

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @FeeCharged   = NULL;
        SET @RefundAmount = NULL;
        THROW;   -- re-raise the original error to the caller
    END CATCH
END;
GO

-- Example (the customer cancels appointment 16):
-- DECLARE @Fee DECIMAL(10,2), @Refund DECIMAL(10,2);
-- EXEC dbo.usp_CancelAppointment
--      @AppointmentID = 16, @CancelledBy = 'Customer', @Reason = 'Schedule conflict',
--      @FeeCharged = @Fee OUTPUT, @RefundAmount = @Refund OUTPUT;
-- SELECT @Fee AS FeeCharged, @Refund AS RefundAmount;
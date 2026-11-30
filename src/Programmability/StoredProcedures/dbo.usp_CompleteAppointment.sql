-- usp_CompleteAppointment: closes out an appointment after the visit, in
-- one transaction: marks its confirmed services as completed and records
-- the full payment for whatever the deposit didn't cover.
--
-- Inputs:
--   @AppointmentID    the appointment to complete
--   @PaymentMethodID  optional stored card (NULL = paid in cash)
-- Outputs:
--   @PaymentID        the new Full Payment row's ID
--   @AmountCharged    dbo.fn_AppointmentTotal minus completed deposits
--
-- Every rule is checked before anything changes. Any failure raises an
-- error (50041-50047) and rolls back, so a failed completion changes
-- nothing. Status changes are logged by trg_AppointmentService_StatusAudit
-- (P5-04).
--
-- Same structure as usp_BookAppointment: same SET options, same
-- TRY / TRAN / COMMIT, same CATCH.
CREATE OR ALTER PROCEDURE dbo.usp_CompleteAppointment
    @AppointmentID    INT,
    @PaymentMethodID  INT           = NULL,
    @PaymentID        INT           OUTPUT,
    @AmountCharged    DECIMAL(10,2) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;   -- any runtime error dooms the transaction

    DECLARE @CustomerID   INT,
            @DepositsPaid DECIMAL(10,2);

    BEGIN TRY
        BEGIN TRAN;

        -- ---------- Validations ----------
        -- UPDLOCK + HOLDLOCK keep two completions of the same appointment
        -- from both passing the checks below.
        SELECT @CustomerID = CustomerID
          FROM dbo.Appointment WITH (UPDLOCK, HOLDLOCK)
         WHERE AppointmentID = @AppointmentID;

        IF @CustomerID IS NULL
            THROW 50041, 'Appointment does not exist.', 1;

        IF EXISTS (SELECT 1 FROM dbo.Cancellation WHERE AppointmentID = @AppointmentID)
            THROW 50042, 'Cancelled appointments cannot be completed.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.AppointmentService
                        WHERE AppointmentID = @AppointmentID AND Status = 'Confirmed')
            THROW 50043, 'Appointment has no confirmed services (it may already be completed).', 1;

        -- fn_AppointmentTotal prices every service on the appointment, so the
        -- charge below is only right when all of them are about to be
        -- completed. A Waitlisted or Cancelled service would be charged for
        -- work that wasn't done; an already Completed one would be charged twice.
        IF EXISTS (SELECT 1 FROM dbo.AppointmentService
                    WHERE AppointmentID = @AppointmentID AND Status <> 'Confirmed')
            THROW 50046, 'Every service on the appointment must be Confirmed to complete it (some are Waitlisted, Cancelled, or already Completed).', 1;

        IF @PaymentMethodID IS NOT NULL
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM dbo.PaymentMethod
                            WHERE PaymentMethodID = @PaymentMethodID
                              AND CustomerID = @CustomerID)
                THROW 50044, 'Payment method does not belong to this appointment''s customer.', 1;

            IF EXISTS (SELECT 1 FROM dbo.PaymentMethod
                        WHERE PaymentMethodID = @PaymentMethodID
                          AND ExpirationDate < CAST(GETDATE() AS DATE))
                THROW 50045, 'Payment method has expired.', 1;
        END

        -- ---------- Money ----------
        SELECT @DepositsPaid = ISNULL(SUM(Amount), 0)
          FROM dbo.Payment
         WHERE AppointmentID = @AppointmentID
           AND Type = 'Deposit'
           AND Status = 'Completed';

        SET @AmountCharged = dbo.fn_AppointmentTotal(@AppointmentID) - @DepositsPaid;

        IF @AmountCharged < 0
            THROW 50047, 'Completed deposits exceed the appointment total.', 1;

        -- ---------- All checks passed: apply ----------
        UPDATE dbo.AppointmentService
           SET Status = 'Completed'
         WHERE AppointmentID = @AppointmentID
           AND Status = 'Confirmed';

        INSERT INTO dbo.Payment (AppointmentID, PaymentMethodID, Amount, Status, ChargedAt, Type)
        VALUES (@AppointmentID, @PaymentMethodID, @AmountCharged, 'Completed', GETDATE(), 'Full Payment');
        SET @PaymentID = SCOPE_IDENTITY();

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SET @PaymentID     = NULL;
        SET @AmountCharged = NULL;
        THROW;   -- re-raise the original error to the caller
    END CATCH
END;
GO

-- Example (complete appointment 16 and charge the balance to card 4):
-- DECLARE @PayID INT, @Charged DECIMAL(10,2);
-- EXEC dbo.usp_CompleteAppointment
--      @AppointmentID = 16, @PaymentMethodID = 4,
--      @PaymentID = @PayID OUTPUT, @AmountCharged = @Charged OUTPUT;
-- SELECT @PayID AS PaymentID, @Charged AS AmountCharged;

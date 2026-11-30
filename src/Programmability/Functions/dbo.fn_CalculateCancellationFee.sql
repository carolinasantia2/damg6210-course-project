-- fn_CalculateCancellationFee: the fee a cancellation should carry, under
-- the cancellation policy of the location where the appointment happens.
-- Returns DECIMAL(10,2).
--
-- Rule (the same one tests/05_appointment_service_data_rows.sql checks):
--   - 0 if the business cancels
--   - 0 if the customer gives at least the policy's NoticePeriod (hours)
--     before the core service starts
--   - otherwise the policy's FeeAmount, capped at what the customer has
--     actually paid, since the fee is withheld from the deposit
--
-- The location is the core service's staff member's location, and notice
-- is measured to the core service's slot start. "Paid" counts payments
-- that went through ('Completed' or 'Refunded'), so the function gives the
-- same answer before and after a cancellation marks a deposit 'Refunded'.
-- Returns 0 if the appointment has no core service row.
--
-- Used by: usp_CancelAppointment.
CREATE OR ALTER FUNCTION dbo.fn_CalculateCancellationFee
(
    @AppointmentID INT,
    @CancelledAt   DATETIME,
    @CancelledBy   VARCHAR(50)
)
RETURNS DECIMAL(10,2)
AS
BEGIN
    DECLARE @SlotStart    DATETIME,
            @NoticePeriod INT,
            @FeeAmount    DECIMAL(10,2),
            @Paid         DECIMAL(10,2);

    IF @CancelledBy = 'Business'
        RETURN 0.00;

    SELECT @SlotStart    = CAST(ts.Date AS DATETIME) + CAST(ts.StartTime AS DATETIME),
           @NoticePeriod = cp.NoticePeriod,
           @FeeAmount    = cp.FeeAmount
      FROM dbo.AppointmentService aps
      JOIN dbo.TimeSlot ts           ON ts.TimeSlotID = aps.TimeSlotID
      JOIN dbo.Staff st              ON st.StaffID    = aps.StaffID
      JOIN dbo.CancellationPolicy cp ON cp.LocationID = st.LocationID
     WHERE aps.AppointmentID = @AppointmentID
       AND aps.ParentAppointmentServiceID IS NULL;

    IF @SlotStart IS NULL
        RETURN 0.00;

    -- Enough notice: no fee
    IF DATEDIFF(MINUTE, @CancelledAt, @SlotStart) >= @NoticePeriod * 60
        RETURN 0.00;

    SELECT @Paid = ISNULL(SUM(Amount), 0)
      FROM dbo.Payment
     WHERE AppointmentID = @AppointmentID
       AND Status IN ('Completed', 'Refunded');

    RETURN CASE WHEN @FeeAmount < @Paid THEN @FeeAmount ELSE @Paid END;
END;
GO

-- Examples from the seed data:
-- SELECT dbo.fn_CalculateCancellationFee(3, '2025-03-18T07:30:00', 'Customer');  -- 10.00 (late, policy fee)
-- SELECT dbo.fn_CalculateCancellationFee(7, '2026-02-17T08:15:00', 'Customer');  -- 25.00 (late, capped at deposit)
-- SELECT dbo.fn_CalculateCancellationFee(1, '2025-02-12T14:30:00', 'Customer');  -- 0.00  (enough notice)
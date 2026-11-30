/*
    IX_Payment_AppointmentID
    What:     Non-clustered index on dbo.Payment (AppointmentID), a foreign key column.
    Used by:  Reporting views and procedures that join Appointment -> Payment
              or look up all payments for one appointment.
*/
DROP INDEX IF EXISTS IX_Payment_AppointmentID ON dbo.Payment;
GO

-- Speeds up Appointment -> Payment joins and "all payments for one appointment" lookups.
CREATE NONCLUSTERED INDEX IX_Payment_AppointmentID
    ON dbo.Payment (AppointmentID);
GO
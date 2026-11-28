/*
    IX_Appointment_CustomerID
    What:     Non-clustered index on dbo.Appointment (CustomerID), a foreign key column.
    Used by:  Reporting views and procedures that join Customer -> Appointment
              or look up all appointments for one customer.
*/
DROP INDEX IF EXISTS IX_Appointment_CustomerID ON dbo.Appointment;
GO

-- Speeds up Customer -> Appointment joins and "appointments for customer X" lookups.
CREATE NONCLUSTERED INDEX IX_Appointment_CustomerID
    ON dbo.Appointment (CustomerID);
GO
/*
    IX_AppointmentService_AppointmentID
    What:     Non-clustered index on dbo.AppointmentService (AppointmentID), a foreign key column.
    Used by:  Reporting views and procedures that join Appointment -> AppointmentService
              or look up all services for one appointment.
*/
DROP INDEX IF EXISTS IX_AppointmentService_AppointmentID ON dbo.AppointmentService;
GO

-- Speeds up Appointment -> AppointmentService joins and "all services for one appointment" lookups.
CREATE NONCLUSTERED INDEX IX_AppointmentService_AppointmentID
    ON dbo.AppointmentService (AppointmentID);
GO
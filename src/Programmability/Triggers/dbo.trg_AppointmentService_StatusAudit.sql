-- AppointmentService status audit trigger.
-- Records actual status changes in AppointmentServiceAudit.
-- Fires automatically on status changes, including those made by usp_CancelAppointment and usp_CompleteAppointment.
-- Supports both single-row and multi-row updates.

CREATE OR ALTER TRIGGER dbo.trg_AppointmentService_StatusAudit
ON dbo.AppointmentService
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    INSERT INTO dbo.AppointmentServiceAudit (
        AppointmentServiceID,
        OldStatus,
        NewStatus
    )
    SELECT
        i.AppointmentServiceID,
        d.Status,
        i.Status
    FROM inserted AS i
    INNER JOIN deleted AS d
        ON i.AppointmentServiceID = d.AppointmentServiceID
    WHERE d.Status <> i.Status;
END;
GO

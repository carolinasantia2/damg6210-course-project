-- AppointmentServiceAudit: records status changes
-- made to appointment services.
-- Used by dbo.trg_AppointmentService_StatusAudit.
-- No foreign key to AppointmentService is defined
-- so audit history survives service deletion.

CREATE TABLE dbo.AppointmentServiceAudit (
    AuditID              INT IDENTITY(1,1) NOT NULL,
    AppointmentServiceID INT NOT NULL,
    OldStatus            VARCHAR(20) NULL,
    NewStatus            VARCHAR(20) NOT NULL,
    ChangedAt            DATETIME NOT NULL
        CONSTRAINT DF_AppointmentServiceAudit_ChangedAt
        DEFAULT GETDATE(),
    ChangedBy            SYSNAME NOT NULL
        CONSTRAINT DF_AppointmentServiceAudit_ChangedBy
        DEFAULT SUSER_SNAME(),

    CONSTRAINT PK_AppointmentServiceAudit
        PRIMARY KEY (AuditID)
);
GO

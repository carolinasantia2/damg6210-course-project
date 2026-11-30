/*
    IX_Staff_LocationID
    What:     Non-clustered index on dbo.Staff (LocationID), a foreign key column.
    Used by:  Reporting views and procedures that join Location -> Staff
              or look up all staff at one location.
*/
DROP INDEX IF EXISTS IX_Staff_LocationID ON dbo.Staff;
GO

-- Speeds up Location -> Staff joins and "all staff at one location" lookups.
CREATE NONCLUSTERED INDEX IX_Staff_LocationID
    ON dbo.Staff (LocationID);
GO
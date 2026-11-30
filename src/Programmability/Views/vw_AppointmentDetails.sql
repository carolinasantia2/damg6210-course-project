-- vw_AppointmentDetails: one row per booked service (AppointmentService),
-- with everything needed to read it on its own: who booked, where, which
-- service, which staff member, when, status, and price.
-- Used by: the Tableau dashboard (P5-09; services by category, appointments
-- over time) and the GUI's appointment list (P5-10).
-- Each row's location comes from its own staff member, so core services and
-- add-ons both show where they happen. IsAddOn = 1 marks add-on rows.
-- Uses dbo.fn_CustomerFullName (P5-03), so create the functions first.
CREATE OR ALTER VIEW dbo.vw_AppointmentDetails
AS
SELECT aps.AppointmentServiceID,
       a.AppointmentID,
       a.BookedAt,
       a.CustomerID,
       dbo.fn_CustomerFullName(a.CustomerID)        AS CustomerName,
       b.Name                                       AS BusinessName,
       l.LocationID,
       l.City                                       AS LocationCity,
       sc.Name                                      AS ServiceCategory,
       sv.Name                                      AS ServiceName,
       CAST(CASE WHEN aps.ParentAppointmentServiceID IS NULL THEN 0 ELSE 1 END AS BIT)
                                                    AS IsAddOn,
       st.FirstName + ' ' + st.LastName             AS StaffName,
       ts.Date                                      AS SlotDate,
       ts.StartTime,
       ts.EndTime,
       aps.Status,
       sv.Price
FROM dbo.AppointmentService aps
JOIN dbo.Appointment     a  ON a.AppointmentID      = aps.AppointmentID
JOIN dbo.Service         sv ON sv.ServiceID         = aps.ServiceID
JOIN dbo.ServiceCategory sc ON sc.ServiceCategoryID = sv.ServiceCategoryID
JOIN dbo.Staff           st ON st.StaffID           = aps.StaffID
JOIN dbo.Location        l  ON l.LocationID         = st.LocationID
JOIN dbo.Business        b  ON b.BusinessID         = l.BusinessID
JOIN dbo.TimeSlot        ts ON ts.TimeSlotID        = aps.TimeSlotID;
GO
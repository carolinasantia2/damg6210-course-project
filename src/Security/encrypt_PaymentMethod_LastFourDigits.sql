-- ---------- Column-level encryption: PaymentMethod.LastFourDigits ----------
-- Encrypts the stored card digits with a symmetric key, so the column holds
-- unreadable bytes and only someone who can open the key sees the digits.
--
-- Key hierarchy (SQL Server's standard pattern):
--   database master key -> certificate -> symmetric key (AES_256) -> data
--
-- Run order: AFTER insert_script.sql, since this encrypts rows that already
-- exist. Full order: create -> insert -> encryption -> indexes -> psm.
--
-- Rerunnable:
--   - The keys live at the database level and survive create_tables.sql
--     dropping the tables, so each one is created only if it doesn't exist.
--   - The column is converted only while it's still CHAR(4). Running this
--     script again skips the conversion instead of encrypting already-
--     encrypted data.
--
-- After this runs, LastFourDigits is VARBINARY(256). No view, function,
-- procedure, or index should reference it (see README, P5 conventions).
-- Anything that stores a new card later must encrypt a CHAR(4) value with
-- ENCRYPTBYKEY, so that CONVERT(CHAR(4), DECRYPTBYKEY(...)) reads it back.
--
-- Note: a real system would supply the master key password from a secret
-- store, never from a file in the repo. It's inline here for the class
-- project so the script runs on its own.

-- 1. Database master key
IF NOT EXISTS (SELECT 1 FROM sys.symmetric_keys WHERE name = '##MS_DatabaseMasterKey##')
BEGIN
    CREATE MASTER KEY ENCRYPTION BY PASSWORD = 'ApptBooking#P5_MasterKey!2026';
    PRINT 'Created database master key.';
END
ELSE
    PRINT 'Database master key already exists, skipped.';
GO

-- 2. Certificate that protects the symmetric key
IF NOT EXISTS (SELECT 1 FROM sys.certificates WHERE name = 'Cert_PaymentMethod')
BEGIN
    CREATE CERTIFICATE Cert_PaymentMethod
        WITH SUBJECT = 'Protects the key that encrypts PaymentMethod card data',
             EXPIRY_DATE = '2030-12-31';
    PRINT 'Created certificate Cert_PaymentMethod.';
END
ELSE
    PRINT 'Certificate Cert_PaymentMethod already exists, skipped.';
GO

-- 3. Symmetric key that encrypts the data
IF NOT EXISTS (SELECT 1 FROM sys.symmetric_keys WHERE name = 'SymKey_PaymentMethod')
BEGIN
    CREATE SYMMETRIC KEY SymKey_PaymentMethod
        WITH ALGORITHM = AES_256
        ENCRYPTION BY CERTIFICATE Cert_PaymentMethod;
    PRINT 'Created symmetric key SymKey_PaymentMethod.';
END
ELSE
    PRINT 'Symmetric key SymKey_PaymentMethod already exists, skipped.';
GO

-- 4. Convert the column from plaintext CHAR(4) to encrypted VARBINARY(256).
--    Runs only while the column is still CHAR(4). Everything happens in one
--    transaction, so a failure leaves the table exactly as it was.
--    Statements that mention the new column are run through EXEC(), because
--    SQL Server checks column names when it compiles the batch, and the new
--    column doesn't exist yet at that point.
IF EXISTS (SELECT 1
             FROM sys.columns c
             JOIN sys.types t ON t.user_type_id = c.user_type_id
            WHERE c.object_id = OBJECT_ID('dbo.PaymentMethod')
              AND c.name = 'LastFourDigits'
              AND t.name = 'char')
BEGIN
    BEGIN TRY
        BEGIN TRAN;

        -- The CHECK (LIKE '[0-9][0-9][0-9][0-9]') references the column and
        -- blocks dropping it. It can't apply to encrypted bytes anyway.
        ALTER TABLE dbo.PaymentMethod
            DROP CONSTRAINT IF EXISTS CK_PaymentMethod_LastFourDigits;

        ALTER TABLE dbo.PaymentMethod
            ADD LastFourDigitsEncrypted VARBINARY(256) NULL;

        OPEN SYMMETRIC KEY SymKey_PaymentMethod
            DECRYPTION BY CERTIFICATE Cert_PaymentMethod;

        EXEC (N'UPDATE dbo.PaymentMethod
                   SET LastFourDigitsEncrypted =
                       ENCRYPTBYKEY(KEY_GUID(''SymKey_PaymentMethod''), LastFourDigits);');

        CLOSE SYMMETRIC KEY SymKey_PaymentMethod;

        ALTER TABLE dbo.PaymentMethod DROP COLUMN LastFourDigits;

        -- sp_rename prints a standard "Caution: Changing any part of an
        -- object name..." message. It's informational, not an error.
        EXEC sp_rename 'dbo.PaymentMethod.LastFourDigitsEncrypted', 'LastFourDigits', 'COLUMN';

        EXEC (N'ALTER TABLE dbo.PaymentMethod
                    ALTER COLUMN LastFourDigits VARBINARY(256) NOT NULL;');

        COMMIT;
        PRINT 'Encrypted PaymentMethod.LastFourDigits.';
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
ELSE
    PRINT 'PaymentMethod.LastFourDigits is already encrypted, skipped.';
GO

-- 5. Demo: the stored value is unreadable bytes, and opening the key
--    decrypts it back to the original digits.
OPEN SYMMETRIC KEY SymKey_PaymentMethod
    DECRYPTION BY CERTIFICATE Cert_PaymentMethod;

SELECT PaymentMethodID,
       CustomerID,
       CardType,
       LastFourDigits                                  AS StoredValue,
       CONVERT(CHAR(4), DECRYPTBYKEY(LastFourDigits))  AS DecryptedLastFour
FROM dbo.PaymentMethod
ORDER BY PaymentMethodID;

CLOSE SYMMETRIC KEY SymKey_PaymentMethod;
GO
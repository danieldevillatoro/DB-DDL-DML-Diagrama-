USE BankAccounts;
GO
IF OBJECT_ID('dbo.sp_GetAccountsUser','P') IS NOT NULL
  DROP PROCEDURE dbo.sp_GetAccountsUser;
GO
CREATE PROCEDURE dbo.sp_GetAccountsUser
  @UserId UNIQUEIDENTIFIER
AS
BEGIN
  SET NOCOUNT ON;

  SELECT
      A.ID,
      A.ACCOUNTNUMBER,
      A.ALIAS,
      A.CURRENCY,
      A.BALANCE,
      A.CREATE_DATETIME
  FROM dbo.ACCOUNTS AS A
  WHERE A.USERID = @UserId
  ORDER BY A.CREATE_DATETIME DESC, A.ID DESC;
END
GO

IF OBJECT_ID('dbo.sp_GetTransactions','P') IS NOT NULL
  DROP PROCEDURE dbo.sp_GetTransactions;
GO
CREATE PROCEDURE dbo.sp_GetTransactions
  @AccountId UNIQUEIDENTIFIER,
  @From DATETIME2(3) = NULL,
  @To   DATETIME2(3) = NULL,
  @Page INT = 1,
  @PageSize INT = 20
AS
BEGIN
  SET NOCOUNT ON;

  IF @Page < 1 SET @Page = 1;
  IF @PageSize < 1 SET @PageSize = 20;

  ;WITH Tx AS (
    SELECT
        T.ID,
        T.ACCOUNTID,
        T.[TYPE],
        T.AMOUNT,
        T.[DESCRIPTION],
        T.BALANCEAFTER,
        T.CREATE_DATETIME,
        ROW_NUMBER() OVER (ORDER BY T.CREATE_DATETIME DESC, T.ID DESC) AS rn
    FROM dbo.TRANSACTIONS AS T
    WHERE T.ACCOUNTID = @AccountId
      AND (@From IS NULL OR T.CREATE_DATETIME >= @From)
      AND (@To   IS NULL OR T.CREATE_DATETIME <= @To)
  )
  SELECT
      ID, ACCOUNTID, [TYPE], AMOUNT, [DESCRIPTION], BALANCEAFTER, CREATE_DATETIME
  FROM Tx
  WHERE rn BETWEEN ((@Page - 1) * @PageSize + 1) AND (@Page * @PageSize)
  ORDER BY CREATE_DATETIME DESC, ID DESC;
END
GO

IF OBJECT_ID('dbo.sp_CreateTransfer','P') IS NOT NULL
  DROP PROCEDURE dbo.sp_CreateTransfer;
GO
CREATE PROCEDURE dbo.sp_CreateTransfer
  @UserId UNIQUEIDENTIFIER,
  @FromAccountId UNIQUEIDENTIFIER,
  @ToAccountId UNIQUEIDENTIFIER,
  @Amount DECIMAL(18,2),
  @Note NVARCHAR(200) = NULL
AS
BEGIN
  SET NOCOUNT ON;

  IF @Amount <= 0
  BEGIN
    THROW 50001, 'El monto debe ser mayor a 0.', 1;
  END

  IF @FromAccountId = @ToAccountId
  BEGIN
    THROW 50002, 'Las cuentas no pueden ser iguales.', 1;
  END

  -- Verificar pertenencia de ambas cuentas al usuario
  IF NOT EXISTS (SELECT 1 FROM dbo.ACCOUNTS WHERE ID = @FromAccountId AND USERID = @UserId)
  BEGIN
    THROW 50003, 'Cuenta origen inválida para el usuario.', 1;
  END

  IF NOT EXISTS (SELECT 1 FROM dbo.ACCOUNTS WHERE ID = @ToAccountId AND USERID = @UserId)
  BEGIN
    THROW 50004, 'Cuenta destino inválida para el usuario.', 1;
  END

  DECLARE @A UNIQUEIDENTIFIER = @FromAccountId;
  DECLARE @B UNIQUEIDENTIFIER = @ToAccountId;

  IF @A > @B
  BEGIN
    SET @A = @ToAccountId;
    SET @B = @FromAccountId;
  END

  SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

  BEGIN TRAN;
  BEGIN TRY
    DECLARE @BalA DECIMAL(18,2);
    DECLARE @BalB DECIMAL(18,2);

    SELECT @BalA = BALANCE
    FROM dbo.ACCOUNTS WITH (UPDLOCK, ROWLOCK)
    WHERE ID = @A;

    SELECT @BalB = BALANCE
    FROM dbo.ACCOUNTS WITH (UPDLOCK, ROWLOCK)
    WHERE ID = @B;

    DECLARE @FromBal DECIMAL(18,2);
    DECLARE @ToBal   DECIMAL(18,2);

    IF @A = @FromAccountId
    BEGIN
      SET @FromBal = @BalA;
      SET @ToBal   = @BalB;
    END
    ELSE
    BEGIN
      SET @FromBal = @BalB;
      SET @ToBal   = @BalA;
    END

    IF @FromBal < @Amount
    BEGIN
      THROW 50005, 'Saldo insuficiente en cuenta origen.', 1;
    END

    -- Debitar origen
    UPDATE dbo.ACCOUNTS
      SET BALANCE = BALANCE - @Amount
    WHERE ID = @FromAccountId;

    DECLARE @NewFromBalance DECIMAL(18,2) =
      (SELECT BALANCE FROM dbo.ACCOUNTS WHERE ID = @FromAccountId);

    INSERT INTO dbo.TRANSACTIONS (ACCOUNTID, [TYPE], AMOUNT, [DESCRIPTION], BALANCEAFTER)
    VALUES (@FromAccountId, 'debit', @Amount, ISNULL(@Note, 'Transferencia'), @NewFromBalance);

    -- Acreditar destino
    UPDATE dbo.ACCOUNTS
      SET BALANCE = BALANCE + @Amount
    WHERE ID = @ToAccountId;

    DECLARE @NewToBalance DECIMAL(18,2) =
      (SELECT BALANCE FROM dbo.ACCOUNTS WHERE ID = @ToAccountId);

    INSERT INTO dbo.TRANSACTIONS (ACCOUNTID, [TYPE], AMOUNT, [DESCRIPTION], BALANCEAFTER)
    VALUES (@ToAccountId, 'credit', @Amount, ISNULL(@Note, 'Transferencia'), @NewToBalance);

    -- Registrar transferencia
    INSERT INTO dbo.TRANSFERS (FROMACCOUNTID, TOACCOUNTID, AMOUNT, NOTE, [STATUS])
    VALUES (@FromAccountId, @ToAccountId, @Amount, @Note, 'success');

    DECLARE @TransferId BIGINT = SCOPE_IDENTITY();

    COMMIT TRAN;

    SELECT
      @TransferId AS TRANSFER_ID,
      @FromAccountId AS FROM_ACCOUNT_ID,
      @ToAccountId   AS TO_ACCOUNT_ID,
      @Amount        AS AMOUNT,
      @Note          AS NOTE,
      'success'      AS [STATUS];
  END TRY
  BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRAN;

    DECLARE @ErrMsg NVARCHAR(2048) = ERROR_MESSAGE();
    DECLARE @ErrNum INT = ERROR_NUMBER();
    DECLARE @ErrState INT = ERROR_STATE();
    THROW @ErrNum, @ErrMsg, @ErrState;
  END CATCH
END
GO


SELECT * FROM USERS


EXEC dbo.sp_GetAccountsUser @UserId = '38802CC7-BE71-452E-BA96-10BBBBCD8B09';
SELECT * FROM TRANSACTIONS
EXEC dbo.sp_GetTransactions
  @AccountId = '980B4683-34D8-4916-8353-C71F8E137A5F',
  @Page = 1, @PageSize = 10;

  SELECT * FROM TRANSFERS

  EXEC dbo.sp_CreateTransfer
  @UserId = '38802CC7-BE71-452E-BA96-10BBBBCD8B09',
  @FromAccountId = '980B4683-34D8-4916-8353-C71F8E137A5F',
  @ToAccountId   = 'A0DB5B39-1171-4677-80E2-8BD4D1C50BD0',
  @Amount = 50.00,
  @Note = N'Test desde SP';




  CREATE PROCEDURE dbo.sp_User_EmailExists
    @Email NVARCHAR(256)
AS
BEGIN
    SELECT EXISTS_EMAIL = CASE WHEN EXISTS(
        SELECT 1 FROM dbo.USERS WHERE EMAIL = @Email
    ) THEN 1 ELSE 0 END;
END


CREATE PROCEDURE dbo.sp_User_Create
    @Id UNIQUEIDENTIFIER,
    @Email NVARCHAR(256),
    @PasswordHash VARBINARY(128),
    @PasswordSalt VARBINARY(32),
    @FullName NVARCHAR(200)
AS
BEGIN
    INSERT INTO dbo.USERS (ID, EMAIL, PASSWORDHASH, PASSWORDSALT, FULLNAME)
    VALUES (@Id, @Email, @PasswordHash, @PasswordSalt, @FullName);
END


CREATE PROCEDURE dbo.sp_User_GetByEmail
    @Email NVARCHAR(256)
AS
BEGIN
    SELECT 
        USER_ID = ID,
        EMAIL,
        PASSWORD_HASH = PASSWORDHASH,
        PASSWORD_SALT = PASSWORDSALT,
        IS_ACTIVE = ISACTIVE
    FROM dbo.USERS
    WHERE EMAIL = @Email;
END



CREATE PROCEDURE dbo.sp_Refresh_Save
    @UserId UNIQUEIDENTIFIER,
    @Token NVARCHAR(500),
    @Expires DATETIME2(3),
    @UserAgent NVARCHAR(200) = NULL,
    @Ip NVARCHAR(45) = NULL
AS
BEGIN
    INSERT INTO dbo.REFRESHTOKENS (USERID, TOKEN, EXPIRESDATE, USERAGENT, IPADDRESS)
    VALUES (@UserId, @Token, @Expires, @UserAgent, @Ip);
END


CREATE PROCEDURE dbo.sp_Refresh_IsValid
    @UserId UNIQUEIDENTIFIER,
    @Token NVARCHAR(500)
AS
BEGIN
    SELECT IS_VALID = CASE WHEN EXISTS(
        SELECT 1 
        FROM dbo.REFRESHTOKENS
        WHERE USERID = @UserId
          AND TOKEN = @Token
          AND REVOKEDDATE IS NULL
          AND EXPIRESDATE > SYSUTCDATETIME()
    ) THEN 1 ELSE 0 END;
END



CREATE PROCEDURE dbo.sp_Refresh_Revoke
    @UserId UNIQUEIDENTIFIER,
    @Token NVARCHAR(500)
AS
BEGIN
    UPDATE dbo.REFRESHTOKENS
    SET REVOKEDDATE = SYSUTCDATETIME()
    WHERE USERID = @UserId AND TOKEN = @Token;
    
    SELECT ROWS_AFFECTED = @@ROWCOUNT;
END

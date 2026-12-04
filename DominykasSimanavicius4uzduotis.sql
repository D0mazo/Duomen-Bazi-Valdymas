-- 1. Abonentas: atributas "nuolaida" DECIMAL(3,2) NOT NULL DEFAULT 0.00
ALTER TABLE Abonentas
ADD nuolaida DECIMAL(3,2) NOT NULL
    CONSTRAINT DF_Abonentas_nuolaida DEFAULT 0.00;
GO
    
-- 2. Asmuo: atributas "elPastas" VARCHAR(50) NULL
ALTER TABLE Asmuo
ADD elPastas VARCHAR(50) NULL;
GO

-- 3. Lentelė Domenas
CREATE TABLE Domenas (
    domenoID    INT IDENTITY(1,1) PRIMARY KEY,
    pavadinimas VARCHAR(15)
);
GO
-- 4. Domenų įrašai
INSERT INTO Domenas (pavadinimas)
VALUES ('gmail.com'), ('yahoo.com'), ('hotmail.com'), ('eif.viko.lt');
GO

-- 5. El. pašto adresai: vardas.pavarde@atsitiktinis_domenas
-- (WHERE su išorės stulpeliu priverčia NEWID() skaičiuoti kiekvienai eilutei atskirai)
UPDATE a
SET a.elPastas = LOWER(a.vardas + '.' + a.pavarde) + '@' + d.pavadinimas
FROM Asmuo a
CROSS APPLY (
    SELECT TOP 1 pavadinimas
    FROM Domenas
    WHERE a.vardas IS NOT NULL
    ORDER BY NEWID()
) d;
GO
    
-- 6. Lentelė Mob_telefonas
CREATE TABLE Mob_telefonas (
    mobTelID    INT PRIMARY KEY,
    gamintojas  VARCHAR(15),
    modelis     VARCHAR(30),
    kaina       FLOAT,
    [kaina/men] FLOAT
);
GO --kiek buvau sutrik3s, nes met4 error, bet matyt buvau paleidęs pora kartu

-- 7. Abonentas: atributas "mobTelID" (NULL, nes ne visi įsigyja telefoną)
ALTER TABLE Abonentas
ADD mobTelID INT NULL;
GO

-- 8. Išorinis raktas Abonentas.mobTelID -> Mob_telefonas.mobTelID
ALTER TABLE Abonentas
ADD CONSTRAINT FK_Abonentas_Mob_telefonas
    FOREIGN KEY (mobTelID) REFERENCES Mob_telefonas(mobTelID);
GO

-- 9. Duomenys iš .txt failo (blogai buvo sukurta lentele neleido BULK atlikti, todel temp lentele pasikūriau iš jos importavau)
CREATE TABLE #tmp (mobTelID VARCHAR(10), gamintojas VARCHAR(15), modelis VARCHAR(30), kaina FLOAT, kainaMen FLOAT);
BULK INSERT #tmp
FROM 'C:\Users\Public\mobilieji-telefonai.txt'
WITH (FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', FIRSTROW = 2);

INSERT INTO Mob_telefonas (mobTelID, gamintojas, modelis, kaina, [kaina/men])
SELECT ROW_NUMBER() OVER (ORDER BY (SELECT NULL)), gamintojas, modelis, kaina, kainaMen
FROM #tmp;
DROP TABLE #tmp;

--jei pakurta būtų buvus iš pat pradžių tai šita tiktų : 
BULK INSERT Mob_telefonas
FROM 'C:\Users\Public\mobilieji-telefonai.txt'
WITH (
    FIELDTERMINATOR = ',',
    ROWTERMINATOR   = '\n',
    FIRSTROW        = 2,
    CODEPAGE        = '65001'
);
GO

-- 10. Telefonai abonentams, kurių sutarties pabaigos data neapibrėžta
UPDATE a
SET a.mobTelID = t.mobTelID
FROM Abonentas a
JOIN #atsitiktinis r ON r.abonentoID = a.abonentoID
JOIN (SELECT mobTelID, ROW_NUMBER() OVER (ORDER BY mobTelID) AS nr
      FROM Mob_telefonas) t ON t.nr = r.nr;

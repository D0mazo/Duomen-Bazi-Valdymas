-- 1. Ar visų asmenų el. paštas įvestas korektiškai
SELECT vardas, pavarde, elPastas,
CASE
WHEN elPastas LIKE '%_@_%._%'
AND elPastas NOT LIKE '%@%@%'
AND elPastas NOT LIKE '% %'
AND elPastas LIKE LOWER(vardas + '.' + pavarde) + '@%'
AND EXISTS (SELECT 1 FROM Domenas d WHERE elPastas LIKE '%@' + d.pavadinimas)
THEN 'Korektiškas'
ELSE 'Nekorektiškas'
END AS busena
FROM Asmuo;
GO
-- 2. El. pašto paslaugų teikėjų paklausos suvestinė
SELECT d.pavadinimas AS teikejas,
COUNT(a.elPastas) AS asmenu_sk,
CAST(100.0 * COUNT(a.elPastas) / NULLIF(SUM(COUNT(a.elPastas)) OVER (), 0) AS DECIMAL(5,2)) AS procentai
FROM Domenas d
LEFT JOIN Asmuo a ON a.elPastas LIKE '%@' + d.pavadinimas
GROUP BY d.pavadinimas
ORDER BY asmenu_sk DESC;
GO

-- 3. Kiekvieno abonento bendras pokalbių laikas
-- (pokalbiai: paslaugos 1 - LT tinklai, 4 - užsienis, 6 - vaizdo skambutis)
CREATE VIEW v_AbonentoPokalbiuLaikas AS
SELECT 
ab.abonentoID,
ab.numeris,
ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) AS trukme_s,
CAST(ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) / 3600 AS VARCHAR(10)) + ':' +
RIGHT('0' + CAST(ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) % 3600 / 60 AS VARCHAR(2)), 2) + ':' +
RIGHT('0' + CAST(ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) % 60 AS VARCHAR(2)), 2) AS trukme
FROM Abonentas ab
LEFT JOIN RysysP2P r 
ON r.abonentoID = ab.abonentoID
AND r.paslaugosID IN (1, 4, 6)
GROUP BY ab.abonentoID, ab.numeris;
GO

-- 4. Kiekvieno asmens ilgiausias pokalbis ir kam skambinta
CREATE VIEW v_IlgiausiasPokalbis AS
WITH p AS (
SELECT 
a.asmensID, a.vardas, a.pavarde, r.adresatoNumeris, r.rysioPradzia,
DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga) AS trukme_s,
ROW_NUMBER() OVER (PARTITION BY a.asmensID
ORDER BY DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga) DESC) AS nr
FROM Asmuo a
JOIN Abonentas ab ON ab.asmensID = a.asmensID
JOIN RysysP2P r   ON r.abonentoID = ab.abonentoID
WHERE r.paslaugosID IN (1, 4, 6)
)
SELECT p.asmensID, p.vardas, p.pavarde, p.trukme_s, p.rysioPradzia,
p.adresatoNumeris,
ISNULL(a2.vardas + ' ' + a2.pavarde, 'Ne RRT abonentas') AS adresatas
FROM p
LEFT JOIN Abonentas ab2 ON ab2.numeris = p.adresatoNumeris
LEFT JOIN Asmuo a2      ON a2.asmensID = ab2.asmensID
WHERE p.nr = 1;
GO

-- 5. Daugiausiai duomenų internetu persiuntę abonentai (po vieną kiekvieno operatoriaus)
CREATE VIEW v_DaugiausiaDuomenu AS
WITH s AS (
SELECT o.operatoriausID, o.operatoriausPavadinimas,
ab.abonentoID, ab.numeris,
SUM(ri.kiekisMB) AS viso_MB,
RANK() OVER (PARTITION BY o.operatoriausID ORDER BY SUM(ri.kiekisMB) DESC) AS vieta
FROM RysysInternetu ri
JOIN Abonentas ab  ON ab.abonentoID = ri.abonentoID
JOIN Planas p  ON p.planoID = ab.planoID
JOIN Operatorius o ON o.operatoriausID = p.operatoriausID
GROUP BY o.operatoriausID, o.operatoriausPavadinimas, ab.abonentoID, ab.numeris
)
SELECT operatoriausPavadinimas, abonentoID, numeris, viso_MB
FROM s
WHERE vieta = 1;
GO

-- 6. Mokėtina suma už mėnesio vietinius skambučius (paslauga 1 - skambučiai į LT tinklus)
-- Kaina skaičiuojama už kiekvieną pradėtą minutę pagal abonento plano įkainį
CREATE FUNCTION fn_VietiniuSkambuciuSuma (@abonentoID INT, @metai INT, @menuo INT)
RETURNS DECIMAL(10,2)
AS
BEGIN
DECLARE @suma DECIMAL(10,2);
SELECT @suma = SUM(CEILING(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga) / 60.0) * pr.kaina)
FROM RysysP2P r
JOIN Abonentas ab ON ab.abonentoID = r.abonentoID
JOIN PlanoRinkinys pr ON pr.planoID = ab.planoID AND pr.paslaugosID = 1
WHERE r.abonentoID = @abonentoID
AND r.paslaugosID = 1
AND YEAR(r.rysioPradzia) = @metai
AND MONTH(r.rysioPradzia) = @menuo;
RETURN ISNULL(@suma, 0);
END;
GO
-- 7. Abonentai, kurie tam tikrą mėnesį bendravo tarpusavyje (skambino ar rašė SMS abipusiai)
CREATE FUNCTION fn_TarpusavyjeBendrave (@metai INT, @menuo INT)
RETURNS TABLE
AS
RETURN
(WITH k AS (
 SELECT DISTINCT r.abonentoID AS nuo, ab2.abonentoID AS kam
FROM RysysP2P r
JOIN Abonentas ab2 ON ab2.numeris = r.adresatoNumeris
WHERE YEAR(r.rysioPradzia) = @metai
AND MONTH(r.rysioPradzia) = @menuo
AND r.abonentoID <> ab2.abonentoID
    )
    SELECT k1.nuo AS abonentas1, a1.numeris AS numeris1,
           k1.kam AS abonentas2, a2.numeris AS numeris2
    FROM k k1
    JOIN k k2          ON k2.nuo = k1.kam AND k2.kam = k1.nuo
    JOIN Abonentas a1  ON a1.abonentoID = k1.nuo
    JOIN Abonentas a2  ON a2.abonentoID = k1.kam
    WHERE k1.nuo < k1.kam
);
GO

-- 8. Sutarties pratęsimas tomis pačiomis sąlygomis
CREATE PROCEDURE sp_PratestiSutarti
@abonentoID INT
AS
BEGIN
SET NOCOUNT ON;
DECLARE @pradzia DATE, @pabaiga DATE, @naujaPabaiga DATE, @menesiai INT;
SELECT @pradzia = sutartiesPradzia, @pabaiga = sutartiesPabaiga
FROM Abonentas
WHERE abonentoID = @abonentoID;
IF @pradzia IS NULL
BEGIN RAISERROR('Abonentas nerastas.', 16, 1);
RETURN;
END;

    IF @pabaiga IS NULL
    BEGIN
        PRINT 'Sutartis neterminuota - pratęsti nereikia.';
        RETURN;
    END;
    SET @menesiai = DATEDIFF(MONTH, @pradzia, @pabaiga);
    SET @naujaPabaiga = DATEADD(MONTH, @menesiai, @pabaiga);

    BEGIN TRANSACTION;
    UPDATE Abonentas
    SET sutartiesPabaiga = @naujaPabaiga
    WHERE abonentoID = @abonentoID;

UPDATE UzsakytaPapildomaPaslauga
SET atsisakymoData = @naujaPabaiga
WHERE abonentoID = @abonentoID
AND CAST(atsisakymoData AS DATE) = @pabaiga;

UPDATE UzsakytaLengvata
SET atsisakymoData = @naujaPabaiga
WHERE abonentoID = @abonentoID
AND CAST(atsisakymoData AS DATE) = @pabaiga;

COMMIT TRANSACTION;

SELECT abonentoID, numeris, sutartiesPradzia, sutartiesPabaiga
FROM Abonentas
WHERE abonentoID = @abonentoID;
END;
GO

-- 9. Abonento mėnesio sąskaita su dedamosiomis dalimis
CREATE FUNCTION fn_AbonentoSaskaita (@abonentoID INT, @metai INT, @menuo INT)
RETURNS @s TABLE (
    eil      INT,
    dedamoji NVARCHAR(100),
    kiekis   DECIMAL(12,2),
    suma     DECIMAL(10,2)
)
AS
BEGIN
DECLARE @nuo DATETIME = DATEFROMPARTS(@metai, @menuo, 1);
DECLARE @iki DATETIME = DATEADD(MONTH, 1, @nuo);
DECLARE @dienos DECIMAL(5,2) = DATEDIFF(DAY, @nuo, @iki);
DECLARE @planoID INT, @operID INT, @planoKaina DECIMAL(10,2), @intPlanoID INT, @nuolaida DECIMAL(3,2);

SELECT @planoID = ab.planoID, @operID = p.operatoriausID, @planoKaina = p.kaina, @intPlanoID = p.internetoPlanoID, @nuolaida = ab.nuolaida
FROM Abonentas ab
JOIN Planas p ON p.planoID = ab.planoID
WHERE ab.abonentoID = @abonentoID;

    -- Plano mėnesinis mokestis
    INSERT @s VALUES (1, N'Plano mokestis', NULL, ISNULL(@planoKaina, 0));

    -- Galiojusios lengvatos: nemokamas kiekis ir mokestis pagal galiojimo dalį
    DECLARE @lg TABLE (paslaugosID INT, nemokamai DECIMAL(12,2), mokestis DECIMAL(10,2));
    INSERT @lg
    SELECT pr.paslaugosID, SUM(ul.kiekis * x.dalis), SUM(ul.kaina * x.dalis)
    FROM UzsakytaLengvata u
    JOIN UzsakomaLengvata ul ON ul.komplektoID = u.komplektoID
    JOIN PlanoRinkinys pr  ON pr.rinkinioID = ul.rinkinioID
    CROSS APPLY 
     (SELECT CASE WHEN u.uzsakymoData > @nuo THEN u.uzsakymoData ELSE @nuo END AS nuoD,
    CASE WHEN u.atsisakymoData IS NULL OR u.atsisakymoData > @iki
    THEN @iki ELSE u.atsisakymoData END AS ikiD) d
    CROSS APPLY 
     (SELECT DATEDIFF(DAY, d.nuoD, d.ikiD) / @dienos AS dalis) x
    WHERE u.abonentoID = @abonentoID AND x.dalis > 0
    GROUP BY pr.paslaugosID;

    -- Skambučiai / SMS / MMS: kiekis ir suma pagal plano įkainius
    -- (skambučiai į užsienį - pagal šalies zoną ir operatorių)
    DECLARE @r TABLE (paslaugosID INT, kiekis DECIMAL(12,2), suma DECIMAL(10,2));
    INSERT @r
    SELECT r.paslaugosID,
           SUM(v.vnt),
           SUM(v.vnt * ISNULL(CASE WHEN r.paslaugosID = 4 THEN pkz.kaina ELSE pr.kaina END, 0))
    FROM RysysP2P r
    CROSS APPLY 
    (SELECT CASE WHEN r.paslaugosID IN (1, 4, 6)
    THEN CEILING(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga) / 60.0)
    ELSE 1 END AS vnt) v
    LEFT JOIN PlanoRinkinys pr ON pr.planoID = @planoID AND pr.paslaugosID = r.paslaugosID
    LEFT JOIN Salis sl ON sl.saliesKodas = r.adresatoSalis
    LEFT JOIN PaslaugosKainaZonoje pkz ON pkz.operatoriausID = @operID
     AND pkz.paslaugosID = r.paslaugosID
     AND pkz.zonosID = sl.zonosID
    WHERE r.abonentoID = @abonentoID
      AND r.rysioPradzia >= @nuo AND r.rysioPradzia < @iki
    GROUP BY r.paslaugosID;

    -- Kiekviena paslauga atskirai, atėmus lengvatos nemokamą kiekį
    INSERT @s
    SELECT 1 + p.paslaugosID, p.paslaugosPavadinimas, ISNULL(r.kiekis, 0), ISNULL(r.suma, 0) -
   CASE WHEN ISNULL(r.kiekis, 0) = 0 THEN 0
   WHEN ISNULL(l.nemokamai, 0) >= r.kiekis THEN r.suma
    ELSE ISNULL(l.nemokamai, 0) * r.suma / r.kiekis END
    FROM Paslauga p
    LEFT JOIN @r r  ON r.paslaugosID = p.paslaugosID
    LEFT JOIN @lg l ON l.paslaugosID = p.paslaugosID;

    -- Lengvatų mokestis
    INSERT @s SELECT 8, N'Užsakytos lengvatos', NULL, ISNULL(SUM(mokestis), 0) FROM @lg;

    -- Internetas
    DECLARE @MB DECIMAL(12,2), @MBplane DECIMAL(12,2) = 0, @papKaina DECIMAL(10,4) = 0, @MBuzs DECIMAL(12,2), @intMokestis DECIMAL(10,2);

    SELECT @MB = ISNULL(SUM(kiekisMB), 0)
    FROM RysysInternetu
    WHERE abonentoID = @abonentoID AND rysioPradzia >= @nuo AND rysioPradzia < @iki;

    SELECT @MBplane = kiekisMB, @papKaina = ISNULL(papildomaKaina, 0)
    FROM InternetoPlanas
    WHERE internetoPlanoID = @intPlanoID;

    SELECT @MBuzs = ISNULL(SUM(ip.kiekisMB * x.dalis), 0), @intMokestis = ISNULL(SUM(ip.kaina * x.dalis), 0)
    FROM UzsakytasInternetoPlanas u
    JOIN InternetoPlanas ip ON ip.internetoPlanoID = u.internetoPlanoID
    CROSS APPLY 
     (SELECT CASE WHEN u.uzsakymoData > @nuo THEN u.uzsakymoData ELSE @nuo END AS nuoD,
     CASE WHEN u.atsisakymoData IS NULL OR u.atsisakymoData > @iki
    THEN @iki ELSE u.atsisakymoData END AS ikiD) d
    CROSS APPLY 
     (SELECT DATEDIFF(DAY, d.nuoD, d.ikiD) / @dienos AS dalis) x
    WHERE u.abonentoID = @abonentoID AND x.dalis > 0;

    DECLARE @virsMB DECIMAL(12,2) = @MB - ISNULL(@MBplane, 0) - @MBuzs;
    IF @virsMB < 0 SET @virsMB = 0;

    INSERT @s VALUES (9, N'Užsakyti interneto planai, MB', @MBuzs, @intMokestis);
    INSERT @s VALUES (10, N'Internetas viršijus limitą, MB', @virsMB, @virsMB * @papKaina);

    -- Papildomos paslaugos, galiojusios tą mėnesį
    INSERT @s
    SELECT 11, N'Papildomos paslaugos', COUNT(*), ISNULL(SUM(opp.kaina), 0)
    FROM UzsakytaPapildomaPaslauga u
    JOIN OperatoriausPapildomaPaslauga opp ON opp.oprPapildomosPslgsID = u.oprPapildomosPslgsID
    WHERE u.abonentoID = @abonentoID
      AND u.uzsakymoData < @iki
      AND (u.atsisakymoData IS NULL OR u.atsisakymoData > @nuo);

    -- Nuolaida ir galutinė suma
    DECLARE @tarpine DECIMAL(10,2) = (SELECT SUM(suma) FROM @s);
    INSERT @s VALUES (12, N'Nuolaida, %', @nuolaida * 100, -@tarpine * @nuolaida);
    INSERT @s VALUES (13, N'VISO MOKĖTI', NULL, @tarpine - @tarpine * @nuolaida);

    RETURN;
END;


--sql Patikrinti

-- 1. El. pašto patikrinimas
SELECT vardas, pavarde, elPastas,
CASE
WHEN elPastas LIKE '%_@_%._%'
AND elPastas NOT LIKE '%@%@%'
AND elPastas NOT LIKE '% %'
AND elPastas LIKE LOWER(vardas + '.' + pavarde) + '@%'
AND EXISTS (SELECT 1 FROM Domenas d WHERE elPastas LIKE '%@' + d.pavadinimas)
THEN 'Korektiškas' ELSE 'Nekorektiškas'
END AS busena
FROM Asmuo;

-- 2. Teikėjų suvestinė
SELECT d.pavadinimas AS teikejas,
COUNT(a.elPastas) AS asmenu_sk,
CAST(100.0 * COUNT(a.elPastas) / NULLIF(SUM(COUNT(a.elPastas)) OVER (), 0) AS DECIMAL(5,2)) AS procentai
FROM Domenas d
LEFT JOIN Asmuo a ON a.elPastas LIKE '%@' + d.pavadinimas
GROUP BY d.pavadinimas
ORDER BY asmenu_sk DESC;

-- 3. Bendras pokalbių laikas
SELECT * FROM v_AbonentoPokalbiuLaikas;

-- 4. Ilgiausias pokalbis
SELECT * FROM v_IlgiausiasPokalbis;

-- 5. Daugiausia duomenų pagal operatorių
SELECT * FROM v_DaugiausiaDuomenu;

-- 6. Vietinių skambučių suma
SELECT dbo.fn_VietiniuSkambuciuSuma(8, 2025, 4) AS suma;

-- 7. Tarpusavyje bendravę abonentai
SELECT * FROM dbo.fn_TarpusavyjeBendrave(2025, 4);

-- 8. Sutarties pratęsimas (pirma parodyk, kokia buvo, tada pratęsk)
SELECT abonentoID, sutartiesPradzia, sutartiesPabaiga FROM Abonentas WHERE abonentoID = 2;
EXEC sp_PratestiSutarti @abonentoID = 2;

-- 9. Mėnesio sąskaita
SELECT * FROM dbo.fn_AbonentoSaskaita(8, 2025, 4) ORDER BY eil;


GO
-- Pvz.: SELECT * FROM dbo.fn_AbonentoSaskaita(1, 2025, 2) ORDER BY eil;

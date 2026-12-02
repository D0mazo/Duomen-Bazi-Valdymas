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
SELECT ab.abonentoID,
       ab.numeris,
       ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) AS trukme_s,
       CAST(ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) / 3600 AS VARCHAR(10)) + ':' +
       RIGHT('0' + CAST(ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) % 3600 / 60 AS VARCHAR(2)), 2) + ':' +
       RIGHT('0' + CAST(ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) % 60 AS VARCHAR(2)), 2) AS trukme
FROM Abonentas ab
LEFT JOIN RysysP2P r ON r.abonentoID = ab.abonentoID
                    AND r.paslaugosID IN (1, 4, 6)
GROUP BY ab.abonentoID, ab.numeris;
GO

-- 4. Kiekvieno asmens ilgiausias pokalbis ir kam skambinta
CREATE VIEW v_IlgiausiasPokalbis AS
WITH p AS (
    SELECT a.asmensID, a.vardas, a.pavarde, r.adresatoNumeris, r.rysioPradzia,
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
    JOIN Planas p      ON p.planoID = ab.planoID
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
    JOIN Abonentas ab     ON ab.abonentoID = r.abonentoID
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
(
    WITH k AS (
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
-- Pvz.: SELECT * FROM dbo.fn_TarpusavyjeBendrave(2025, 2);
-- 8. Sutarties pratęsimas tomis pačiomis sąlygomis
-- Sutartis pratęsiama tokiai pačiai trukmei, o paslaugos ir lengvatos,
-- kurios baigėsi kartu su sutartimi, pratęsiamos iki naujos pabaigos datos.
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
    BEGIN
        RAISERROR('Abonentas nerastas.', 16, 1);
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
-- Pvz.: EXEC sp_PratestiSutarti @abonentoID = 2;

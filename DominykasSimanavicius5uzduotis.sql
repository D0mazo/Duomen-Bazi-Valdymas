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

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

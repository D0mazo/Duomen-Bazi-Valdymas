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

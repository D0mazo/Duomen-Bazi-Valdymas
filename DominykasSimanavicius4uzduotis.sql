-- 1. Abonentas: atributas "nuolaida" DECIMAL(3,2) NOT NULL DEFAULT 0.00
ALTER TABLE Abonentas
ADD nuolaida DECIMAL(3,2) NOT NULL
    CONSTRAINT DF_Abonentas_nuolaida DEFAULT 0.00;
GO

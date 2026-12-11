-- AlterTable
ALTER TABLE "users" ADD COLUMN     "allObras" BOOLEAN NOT NULL DEFAULT true;

-- AlterTable
ALTER TABLE "assets" ADD COLUMN     "obraId" TEXT;

-- CreateTable
CREATE TABLE "_ObraToUser" (
    "A" TEXT NOT NULL,
    "B" TEXT NOT NULL
);

-- CreateIndex
CREATE UNIQUE INDEX "_ObraToUser_AB_unique" ON "_ObraToUser"("A", "B");

-- CreateIndex
CREATE INDEX "_ObraToUser_B_index" ON "_ObraToUser"("B");

-- CreateIndex
CREATE INDEX "assets_obraId_idx" ON "assets"("obraId");

-- AddForeignKey
ALTER TABLE "assets" ADD CONSTRAINT "assets_obraId_fkey" FOREIGN KEY ("obraId") REFERENCES "obras"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "_ObraToUser" ADD CONSTRAINT "_ObraToUser_A_fkey" FOREIGN KEY ("A") REFERENCES "obras"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "_ObraToUser" ADD CONSTRAINT "_ObraToUser_B_fkey" FOREIGN KEY ("B") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;


-- ---------------------------------------------------------------------------
-- Preenche a obra atual dos equipamentos que já existem.
-- Devolvidos à locadora ficam sem obra (só a Matriz vê).
-- ---------------------------------------------------------------------------

-- 1. Obra da entrega ativa
UPDATE "assets" a SET "obraId" = al."obraId"
FROM "asset_allocations" al
WHERE al."assetId" = a."id" AND al."isActive" AND al."obraId" IS NOT NULL
  AND a."status" <> 'DEVOLVIDO';

-- 2. Obra da última entrega (equipamento em estoque, manutenção ou descartado)
UPDATE "assets" a SET "obraId" = (
  SELECT al."obraId" FROM "asset_allocations" al
  WHERE al."assetId" = a."id" AND al."obraId" IS NOT NULL
  ORDER BY al."deliveryDate" DESC, al."createdAt" DESC LIMIT 1)
WHERE a."obraId" IS NULL AND a."status" <> 'DEVOLVIDO';

-- 3. Entregas antigas que só têm o nome do cliente/local em texto livre
UPDATE "assets" a SET "obraId" = o."id"
FROM "asset_allocations" al, "obras" o,
  (VALUES ('DOISA POTENGI', 'EQUIP - DOIS A - POTENGI'),
          ('DOISA RESERVA PIPA', 'EQUIP - RESERVA PIPA'),
          ('Gerencia de Incorporaçõe', 'EQUIP - GERENCIA INCORPORACOES'),
          ('PE SERRA DA PALMEIRA', 'EQUIP - PE SERRA DA PALMEIRA'),
          ('UFV NORONHA VERDE', 'EQUIP - UFV NORONHA VERDE')) AS m(cliente, obra)
WHERE a."obraId" IS NULL AND a."status" <> 'DEVOLVIDO'
  AND al."assetId" = a."id" AND al."isActive" AND al."clientName" = m.cliente
  AND o."costCenterLabel" = m.obra;

-- 4. O restante (equipamentos da Sede por departamento, nunca entregues a uma obra) fica na Matriz
UPDATE "assets" a SET "obraId" = o."id"
FROM "obras" o
WHERE a."obraId" IS NULL AND a."status" <> 'DEVOLVIDO'
  AND o."costCenterLabel" = 'EQUIP - DOIS A NATAL - SEDE';

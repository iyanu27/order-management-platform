-- Storefront: multi-item orders, product catalogue fields.
-- Written to preserve data from the original single-product order model.

-- Product: catalogue fields. Backfill SKU for existing rows before enforcing NOT NULL.
ALTER TABLE "Product" ADD COLUMN "sku" TEXT;
ALTER TABLE "Product" ADD COLUMN "category" TEXT NOT NULL DEFAULT 'general';
ALTER TABLE "Product" ADD COLUMN "imageUrl" TEXT;
UPDATE "Product" SET "sku" = 'SKU-' || LPAD("id"::TEXT, 5, '0') WHERE "sku" IS NULL;
ALTER TABLE "Product" ALTER COLUMN "sku" SET NOT NULL;
CREATE UNIQUE INDEX "Product_sku_key" ON "Product"("sku");
CREATE INDEX "Product_category_idx" ON "Product"("category");

-- OrderItem: one row per product in an order.
CREATE TABLE "OrderItem" (
    "id" SERIAL NOT NULL,
    "orderId" INTEGER NOT NULL,
    "productId" INTEGER NOT NULL,
    "quantity" INTEGER NOT NULL,
    "unitPrice" DECIMAL(10,2) NOT NULL,

    CONSTRAINT "OrderItem_pkey" PRIMARY KEY ("id")
);
CREATE INDEX "OrderItem_orderId_idx" ON "OrderItem"("orderId");

-- Order: rename customer, add contact + money columns.
ALTER TABLE "Order" RENAME COLUMN "customer" TO "customerName";
ALTER TABLE "Order" ADD COLUMN "customerEmail" TEXT;
ALTER TABLE "Order" ADD COLUMN "subtotal" DECIMAL(10,2) NOT NULL DEFAULT 0;
ALTER TABLE "Order" ADD COLUMN "shipping" DECIMAL(10,2) NOT NULL DEFAULT 0;
ALTER TABLE "Order" ADD COLUMN "total" DECIMAL(10,2) NOT NULL DEFAULT 0;
ALTER TABLE "Order" ALTER COLUMN "status" SET DEFAULT 'CONFIRMED';
CREATE INDEX "Order_customerEmail_idx" ON "Order"("customerEmail");

-- Move each legacy order's single product line into OrderItem and compute totals.
INSERT INTO "OrderItem" ("orderId", "productId", "quantity", "unitPrice")
SELECT o."id", o."productId", o."quantity", p."price"
FROM "Order" o
JOIN "Product" p ON p."id" = o."productId";

UPDATE "Order" o
SET "subtotal" = i.amount, "total" = i.amount
FROM (
    SELECT "orderId", SUM("quantity" * "unitPrice") AS amount
    FROM "OrderItem"
    GROUP BY "orderId"
) i
WHERE i."orderId" = o."id";

-- Drop the legacy single-product columns.
ALTER TABLE "Order" DROP CONSTRAINT "Order_productId_fkey";
ALTER TABLE "Order" DROP COLUMN "productId";
ALTER TABLE "Order" DROP COLUMN "quantity";

-- Foreign keys
ALTER TABLE "OrderItem" ADD CONSTRAINT "OrderItem_orderId_fkey" FOREIGN KEY ("orderId") REFERENCES "Order"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "OrderItem" ADD CONSTRAINT "OrderItem_productId_fkey" FOREIGN KEY ("productId") REFERENCES "Product"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

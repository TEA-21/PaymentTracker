-- CreateTable
CREATE TABLE "Transaction" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "createdAt" DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" DATETIME NOT NULL,
    "isEncrypted" BOOLEAN NOT NULL DEFAULT true,
    "encryptedData" TEXT,
    "iv" TEXT,
    "authTag" TEXT,
    "amount" REAL,
    "merchant" TEXT,
    "category" TEXT,
    "notes" TEXT
);

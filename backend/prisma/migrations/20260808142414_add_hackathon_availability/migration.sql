-- CreateTable
CREATE TABLE "HackathonAvailability" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "externalId" TEXT NOT NULL,
    "hackathonSnapshot" JSONB NOT NULL,
    "note" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "HackathonAvailability_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "HackathonAvailability_externalId_createdAt_idx" ON "HackathonAvailability"("externalId", "createdAt");

-- CreateIndex
CREATE UNIQUE INDEX "HackathonAvailability_userId_externalId_key" ON "HackathonAvailability"("userId", "externalId");

-- AddForeignKey
ALTER TABLE "HackathonAvailability" ADD CONSTRAINT "HackathonAvailability_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

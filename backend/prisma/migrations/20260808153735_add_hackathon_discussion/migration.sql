-- CreateTable
CREATE TABLE "HackathonPost" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "externalId" TEXT NOT NULL,
    "body" TEXT NOT NULL,
    "hiddenAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "HackathonPost_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "HackathonPost_externalId_createdAt_idx" ON "HackathonPost"("externalId", "createdAt");

-- CreateIndex
CREATE INDEX "HackathonPost_userId_idx" ON "HackathonPost"("userId");

-- AddForeignKey
ALTER TABLE "HackathonPost" ADD CONSTRAINT "HackathonPost_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

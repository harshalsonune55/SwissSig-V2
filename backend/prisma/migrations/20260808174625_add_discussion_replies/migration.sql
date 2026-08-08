-- AlterEnum
ALTER TYPE "NotificationKind" ADD VALUE 'DISCUSSION_REPLY_TO_YOU';

-- AlterTable
ALTER TABLE "HackathonPost" ADD COLUMN     "replyToAuthorName" TEXT,
ADD COLUMN     "replyToExcerpt" TEXT,
ADD COLUMN     "replyToId" TEXT;

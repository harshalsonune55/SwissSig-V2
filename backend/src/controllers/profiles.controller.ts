import { NextFunction, Request, Response } from "express";
import { z } from "zod";
import * as profilesService from "../services/profiles.service";
import * as connectionsService from "../services/connections.service";
import * as moderationService from "../services/moderation.service";
import { ApiError } from "../types";

/**
 * Field caps are deliberately tight. A roster card has to be scannable, and every one of
 * these strings is shown to strangers.
 */
export const saveProfileSchema = z.object({
  displayName: z.string().trim().min(1).max(40).optional(),
  headline: z.string().trim().max(80).nullish(),
  college: z.string().trim().max(100).nullish(),
  bio: z.string().trim().max(500).nullish(),
  achievements: z.array(z.string().trim().min(1).max(80)).max(8).default([]),
  specialities: z.array(z.string().trim().min(1).max(40)).max(8).default([]),
  contactEmail: z.string().trim().email().max(254).nullish(),
  // E.164 length rather than real phone validation, which is a rabbit hole with no bottom.
  // The client builds `wa.me/<digits>` from whatever passes this.
  whatsapp: z.string().trim().regex(/^\+?[0-9]{8,15}$/, "Enter a phone number with 8-15 digits.").nullish(),
  instagram: z.string().trim().regex(/^[A-Za-z0-9._]{1,30}$/, "That doesn't look like an Instagram handle.").nullish(),
  // 1...9 mirrors `Avatar.count` in the iOS asset catalog. Anything outside that range
  // renders as a missing image, so it is rejected here rather than stored and served.
  avatarIndex: z.number().int().min(1).max(9).nullish(),
});

export async function getMyProfileHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const profile = await profilesService.getMyProfile(req.userId as string);
    res.status(200).json({ profile });
  } catch (err) {
    next(err);
  }
}

export async function saveMyProfileHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    // Deliberately not logged, here or anywhere: this body carries a phone number.
    const profile = await profilesService.saveMyProfile(req.userId as string, req.body);
    res.status(200).json({ profile });
  } catch (err) {
    next(err);
  }
}

export async function getProfileHandler(req: Request, res: Response, next: NextFunction): Promise<void> {
  try {
    const viewerId = req.userId as string;
    const targetUserId = req.params.userId;

    if (targetUserId === viewerId) {
      const profile = await profilesService.getMyProfile(viewerId);
      res.status(200).json({ profile });
      return;
    }

    // A block hides each from the other, and the 404 is the same one an unknown profile
    // gets — never confirm to a blocked person that the account is still there.
    if (await moderationService.isBlockedBetween(viewerId, targetUserId)) {
      throw new ApiError(404, "NOT_FOUND", "That profile isn't available.");
    }

    // Connections are per-hackathon, so contact visibility is too. Without a hackathon in
    // the query there is no context in which the pair could be connected, and the safe
    // answer is the public profile.
    const externalId = typeof req.query.hackathon === "string" ? req.query.hackathon : null;
    if (!externalId) {
      const profile = await profilesService.getProfile(targetUserId, {
        connectionState: "none",
        includeContact: false,
      });
      res.status(200).json({ profile });
      return;
    }

    const states = await connectionsService.resolveConnectionStates(viewerId, [targetUserId], externalId);
    const connectionState = states.get(targetUserId) ?? "none";

    const profile = await profilesService.getProfile(targetUserId, {
      connectionState,
      // The one place contact details are unlocked, and only on the server's own reading of
      // the connection — never on anything the client asked for.
      includeContact: connectionState === "connected",
    });
    res.status(200).json({ profile });
  } catch (err) {
    next(err);
  }
}

import { NextFunction, Request, Response } from "express";
import { ApiError } from "../types";
import { logger } from "../utils/logger";

export function notFoundHandler(_req: Request, res: Response): void {
  res.status(404).json({ error: "NOT_FOUND", message: "Route not found" });
}

export function errorHandler(err: unknown, _req: Request, res: Response, _next: NextFunction): void {
  if (err instanceof ApiError) {
    res.status(err.status).json({ error: err.code, message: err.message, fields: err.fields });
    return;
  }

  logger.error(err);
  res.status(500).json({ error: "INTERNAL_ERROR", message: "Something went wrong" });
}

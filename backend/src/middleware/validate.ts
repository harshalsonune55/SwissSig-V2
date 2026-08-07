import { NextFunction, Request, Response } from "express";
import { ZodSchema } from "zod";
import { ApiError } from "../types";

export function validateBody(schema: ZodSchema) {
  return (req: Request, _res: Response, next: NextFunction): void => {
    const result = schema.safeParse(req.body);
    if (!result.success) {
      const fields: Record<string, string> = {};
      for (const issue of result.error.issues) {
        fields[issue.path.join(".") || "_"] = issue.message;
      }
      next(new ApiError(400, "VALIDATION_ERROR", "Invalid request body", fields));
      return;
    }
    req.body = result.data;
    next();
  };
}

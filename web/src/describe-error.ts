import { AIError } from "firebase/ai";

export interface ErrorSummary {
  name: string;
  code?: string;
  message: string;
  httpStatus?: number;
  httpStatusText?: string;
  details?: unknown;
}

export function describeError(e: unknown): ErrorSummary {
  if (e instanceof AIError) {
    return {
      name: e.name,
      code: e.code,
      message: e.message,
      httpStatus: e.customErrorData?.status,
      httpStatusText: e.customErrorData?.statusText,
      details: e.customErrorData?.errorDetails,
    };
  }
  if (e instanceof Error) {
    return { name: e.name, message: e.message, code: (e as { code?: string }).code };
  }
  return { name: "Unknown", message: String(e) };
}

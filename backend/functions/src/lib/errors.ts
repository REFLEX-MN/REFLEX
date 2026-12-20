export class HttpError extends Error {
    readonly statusCode: number;
    readonly code: string;
    readonly details?: unknown;

    constructor(statusCode: number, code: string, message: string, details?: unknown) {
        super(message);
        this.name = "HttpError";
        this.statusCode = statusCode;
        this.code = code;
        this.details = details;
    }
}

export function badRequest(code: string, message: string, details?: unknown): never {
    throw new HttpError(400, code, message, details);
}

export function unauthorized(message = "Authentication required"): never {
    throw new HttpError(401, "unauthorized", message);
}

export function forbidden(message = "Permission denied"): never {
    throw new HttpError(403, "forbidden", message);
}

export function notFound(message = "Resource not found"): never {
    throw new HttpError(404, "not_found", message);
}

export function conflict(code: string, message: string, details?: unknown): never {
    throw new HttpError(409, code, message, details);
}

export function serviceUnavailable(code: string, message: string): never {
    throw new HttpError(503, code, message);
}

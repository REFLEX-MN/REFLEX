function asUpperCode(value: unknown) {
    return typeof value === "string" ? value.toUpperCase() : "";
}

export function isDependencyUnavailableError(error: unknown): boolean {
    if (error == null || typeof error !== "object") {
        return false;
    }

    const code = (error as { code?: unknown }).code;
    if (code === 14 || code === "14") {
        return true;
    }

    const normalizedCode = asUpperCode(code);
    if (["UNAVAILABLE", "ETIMEDOUT", "ECONNREFUSED", "EHOSTUNREACH"].includes(normalizedCode)) {
        return true;
    }

    const message = error instanceof Error
        ? error.message.toLowerCase()
        : typeof (error as { message?: unknown }).message === "string"
            ? ((error as { message: string }).message).toLowerCase()
            : "";

    return message.includes("could not load the default credentials")
        || message.includes("service unavailable")
        || message.includes("deadline exceeded")
        || message.includes("failed to connect");
}

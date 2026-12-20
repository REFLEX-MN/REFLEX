import type { FastifyRequest } from "fastify";
import { auth } from "../firebase";
import { forbidden, serviceUnavailable, unauthorized } from "./errors";
import { normalizePhone } from "./utils";

export type AuthenticatedViewer = {
    uid: string;
    role: "customer" | "staff" | "admin";
    phone: string | null;
    email: string | null;
    claims: Record<string, unknown>;
};

// Error codes where Firebase Auth has definitively rejected the token. Any
// other failure (network, quota, auth/internal-error) is an Auth-server
// problem and must NOT sign the user out as a 401.
const DEFINITIVE_AUTH_REJECTIONS = new Set([
    "auth/argument-error",
    "auth/id-token-expired",
    "auth/id-token-revoked",
    "auth/invalid-id-token",
    "auth/session-cookie-expired",
    "auth/session-cookie-revoked",
    "auth/user-disabled",
    "auth/user-not-found",
]);

// Successful revocation checks are cached briefly so read-heavy admin
// browsing doesn't pay an Auth-server round-trip on every request. Trade-off:
// a revocation/demotion can take up to this long to bite (vs. the 1h token
// expiry without checkRevoked at all).
const REVOCATION_CHECK_TTL_MS = 60_000;
const REVOCATION_CACHE_MAX_ENTRIES = 1_000;
const revocationCheckedAt = new Map<string, number>();

function revocationRecentlyVerified(key: string): boolean {
    const checkedAt = revocationCheckedAt.get(key);
    return checkedAt != null && Date.now() - checkedAt < REVOCATION_CHECK_TTL_MS;
}

function recordRevocationCheck(key: string) {
    if (revocationCheckedAt.size >= REVOCATION_CACHE_MAX_ENTRIES) {
        const oldest = revocationCheckedAt.keys().next().value;
        if (oldest != null) revocationCheckedAt.delete(oldest);
    }
    revocationCheckedAt.set(key, Date.now());
}

export function resetRevocationCheckCache() {
    revocationCheckedAt.clear();
}

export async function authenticateAuthorizationHeader(headerValue: string): Promise<AuthenticatedViewer> {
    const match = headerValue.match(/^Bearer\s+(.+)$/i);
    if (!match) {
        unauthorized("Invalid bearer token");
    }

    try {
        let decoded = await auth.verifyIdToken(match[1]);
        const cacheKey = `${decoded.uid}:${decoded.iat}`;
        if (!revocationRecentlyVerified(cacheKey)) {
            decoded = await auth.verifyIdToken(match[1], true);
            recordRevocationCheck(cacheKey);
        }
        const role = (typeof decoded.role === "string" ? decoded.role : "customer") as AuthenticatedViewer["role"];

        return {
            uid: decoded.uid,
            role,
            phone: decoded.phone_number ? normalizePhone(decoded.phone_number) : null,
            email: decoded.email || null,
            claims: decoded as Record<string, unknown>,
        };
    } catch (error) {
        const code = typeof error === "object" && error != null && "code" in error
            ? String((error as { code: unknown }).code)
            : "";
        if (DEFINITIVE_AUTH_REJECTIONS.has(code)) {
            unauthorized("Invalid or expired bearer token");
        }
        serviceUnavailable("auth_unavailable", "Authentication service temporarily unavailable");
    }
}

export async function authenticateOptional(request: FastifyRequest): Promise<AuthenticatedViewer | null> {
    const headerValue = request.headers.authorization;
    if (!headerValue) return null;
    return authenticateAuthorizationHeader(headerValue);
}

export function requireViewer(request: FastifyRequest): AuthenticatedViewer {
    if (!request.viewer) {
        unauthorized();
    }
    return request.viewer;
}

export function requireRole(request: FastifyRequest, allowed: Array<AuthenticatedViewer["role"]>): AuthenticatedViewer {
    const viewer = requireViewer(request);
    if (!allowed.includes(viewer.role)) {
        forbidden();
    }
    return viewer;
}

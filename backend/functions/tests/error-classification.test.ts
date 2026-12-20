import { describe, expect, it } from "vitest";
import { isDependencyUnavailableError } from "../src/lib/error-classification";

describe("dependency error classification", () => {
    it("detects missing default credentials errors", () => {
        const error = new Error("Could not load the default credentials. Browse to docs.");
        expect(isDependencyUnavailableError(error)).toBe(true);
    });

    it("detects gRPC unavailable codes", () => {
        expect(isDependencyUnavailableError({ code: 14 })).toBe(true);
        expect(isDependencyUnavailableError({ code: "UNAVAILABLE" })).toBe(true);
        expect(isDependencyUnavailableError({ code: "ECONNREFUSED" })).toBe(true);
    });

    it("returns false for ordinary validation errors", () => {
        const error = new Error("Invalid request");
        expect(isDependencyUnavailableError(error)).toBe(false);
    });
});

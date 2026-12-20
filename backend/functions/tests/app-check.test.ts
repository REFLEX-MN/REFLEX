import { describe, expect, it } from "vitest";
import { requiresCustomerAppCheck } from "../src/lib/app-check";

describe("requiresCustomerAppCheck", () => {
    it("requires App Check on customer and admin API routes", () => {
        expect(requiresCustomerAppCheck("/v1/orders?limit=10")).toBe(true);
        expect(requiresCustomerAppCheck("/v1/admin/dashboard")).toBe(true);
        expect(requiresCustomerAppCheck("/v1/session/bootstrap")).toBe(true);
        expect(requiresCustomerAppCheck("/v1/me")).toBe(true);
        expect(requiresCustomerAppCheck("/v1/reviews")).toBe(true);
    });

    it("skips App Check on webhook and non-v1 routes", () => {
        expect(requiresCustomerAppCheck("/healthz")).toBe(false);
        expect(requiresCustomerAppCheck("/v1/webhooks/qpay")).toBe(false);
    });

    it("skips App Check on public read-only routes so warmers and previews keep working", () => {
        expect(requiresCustomerAppCheck("/v1/catalog/home?warm=1")).toBe(false);
        expect(requiresCustomerAppCheck("/v1/catalog/products")).toBe(false);
        expect(requiresCustomerAppCheck("/v1/media/thumbnail?objectPath=products/a.jpg")).toBe(false);
        expect(requiresCustomerAppCheck("/v1/search")).toBe(false);
        expect(requiresCustomerAppCheck("/v1/delivery/metadata/boxfox")).toBe(false);
    });
});

import { afterEach, expect, test, vi } from "vitest";
import { connected } from "./connected";

vi.mock("firebase/app", () => ({initializeApp: () => ({})}));
vi.mock("firebase/auth", () => ({
  getAuth: () => ({currentUser:{getIdToken: async () => "test-token"}}),
}));
vi.mock("firebase/app-check", () => ({}));

afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

test("connected checkout sends the same retry key and preserves a previously paid order", async () => {
  for (const key of ["API_BASE","FIREBASE_API_KEY","FIREBASE_AUTH_DOMAIN","FIREBASE_PROJECT_ID","FIREBASE_APP_ID"]) {
    vi.stubEnv("VITE_"+key, "https://example.invalid");
  }
  vi.stubEnv("VITE_APP_CHECK_SITE_KEY", "");
  const fetch = vi.fn(async (_url: string, _init: RequestInit) =>
    Response.json({code:"earlier_order_paid",details:{orderId:"earlier"}},{status:409}));
  vi.stubGlobal("fetch", fetch);
  const api = connected();
  const body = {items:[{productId:"jacket", size:"S", quantity:1}], deliveryOption:"pickup"} as const;
  for (let attempt = 0; attempt < 2; attempt++) {
    await expect(api.checkout({...body, items:[...body.items]}, "same-key")).rejects.toMatchObject({
      code:"earlier_order_paid", orderId:"earlier",
    });
  }
  expect(fetch).toHaveBeenCalledTimes(2);
  for (const [url, init] of fetch.mock.calls) {
    expect(url).toBe("https://example.invalid/v1/orders/checkout/qpay");
    const headers = new Headers(init.headers);
    expect(headers.get("Idempotency-Key")).toBe("same-key");
    expect(headers.get("Authorization")).toBe("Bearer test-token");
    expect(init.body).toBe(JSON.stringify(body));
  }
});

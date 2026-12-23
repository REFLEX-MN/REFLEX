import { expect, it } from "vitest";
import { bankName } from "./purchaseBank";

it("recognizes QPay bank apps and excludes unfamiliar targets", () => {
  expect(bankName("khanbank://qpay/pay?id=1")).toBe("Khan Bank");
  expect(bankName("TDBMBank://qpay/pay?id=1")).toBe("TDB Bank");
  expect(bankName("https://khanbank.example")).toBeUndefined();
  expect(bankName("otherbank://qpay/pay?id=1")).toBeUndefined();
  expect(bankName("javascript://khanbank")).toBeUndefined();
});

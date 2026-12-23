import { fileURLToPath } from "node:url";
import react from "@vitejs/plugin-react";
import { defineConfig } from "vitest/config";

export default defineConfig({
  plugins: [react()],
  resolve: {
    alias: {
      "@reflex/contracts": fileURLToPath(new URL("../../shared/contracts/src/index.ts", import.meta.url)),
    },
  },
  test: { include: ["src/**/*.test.ts"] },
});

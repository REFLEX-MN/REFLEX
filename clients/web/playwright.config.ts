import { defineConfig } from "@playwright/test";

const baseURL = "http://127.0.0.1:5199";
export default defineConfig({
  testDir: "./e2e",
  timeout: 60000,
  use: {baseURL, channel: process.env.PW_CHANNEL, trace:"retain-on-failure"},
  webServer: {
    command: "vite build --outDir dist-e2e && vite preview --outDir dist-e2e --host 127.0.0.1 --port 5199 --strictPort",
    url:baseURL, env:{VITE_STORE_MODE:"demo"},
  },
});

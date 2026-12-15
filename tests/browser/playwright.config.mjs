import { defineConfig } from "@playwright/test";
import { fileURLToPath } from "node:url";

const workspace = fileURLToPath(new URL("../../", import.meta.url));

export default defineConfig({
  testDir: ".",
  globalSetup: "./preview-scratch.mjs",
  reporter: [["list", { printSteps: true }]],
  workers: 1,
  timeout: 60_000,
  use: {
    channel: "chrome",
    actionTimeout: 10_000,
    navigationTimeout: 15_000,
  },
  projects: [previewProject("ios-checklist", 8010), previewProject("uikit-guests", 8011)],
});

function previewProject(example, port) {
  const baseURL = `http://127.0.0.1:${port}`;
  return {
    name: example,
    testMatch: `**/${example}.spec.mjs`,
    use: { baseURL },
    webServer: {
      name: `${example} startup`,
      command: `TMPDIR="$PILOTCLAW_SMOKE_TMPDIR" cargo run --locked --manifest-path engine/Cargo.toml --bin pilotclaw -- run examples/${example} ${port}`,
      cwd: workspace,
      url: `${baseURL}/?app=ios`,
      reuseExistingServer: false,
      stdout: "pipe",
      timeout: 300_000,
    },
  };
}

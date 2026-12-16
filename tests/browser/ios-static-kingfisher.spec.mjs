import { expect, test } from "@playwright/test";
import { fileURLToPath } from "node:url";
import { canvasPixels, openPreview } from "./preview.mjs";

test.use({ deviceScaleFactor: 2 });

test("processes a network cover in Swift, switches to a provider, and reuses the processed cache", async ({ page }) => {
  let release;
  const gate = new Promise((resolve) => { release = resolve; });
  let networkRequests = 0;
  await page.route("https://covers.pilotclaw.test/cover", async (route) => {
    networkRequests++;
    await gate;
    await route.fulfill({
      headers: { "access-control-allow-origin": "*" },
      path: fileURLToPath(new URL("../../examples/ios-images/Resources/opaque.jpg", import.meta.url)),
    });
  });
  await page.route("https://covers.pilotclaw.test/delayed", () => {});

  const inspect = page.getByRole("button", { name: "Inspect image", exact: true });
  const count = page.getByText("24 × 16 pixels", { exact: true });
  const inspectSize = () => expect.poll(async () => {
    await inspect.click();
    return count.isVisible();
  }).toBe(true);
  const readCover = async (predicate) => {
    const [color] = await canvasPixels(page, [[181, 48]]);
    return predicate(color);
  };
  const green = ([r, g, b]) => r < 65 && g > 170 && b < 80;
  const red = ([r, g, b]) => r > 210 && g < 60 && b < 60;

  try {
    await openPreview(page, inspect, "/?app=ios&width=320&height=420");
    await expect.poll(() => networkRequests).toBe(1);
    expect(await readCover(([r, g, b]) => Math.max(r, g, b) - Math.min(r, g, b) < 4)).toBe(true);
    release();
    await expect.poll(() => readCover(green)).toBe(true);
    await inspectSize();

    const delayed = page.waitForRequest("https://covers.pilotclaw.test/delayed");
    await page.getByRole("button", { name: "Load delayed cover" }).click();
    await delayed;
    const cancelled = page.waitForEvent("requestfailed", { predicate: (request) => request.url().endsWith("/delayed") });
    await page.getByRole("button", { name: "Load provider cover" }).click();
    await cancelled;
    await expect.poll(() => readCover(red)).toBe(true);
    await inspectSize();

    await page.getByRole("button", { name: "Return to network cover" }).click();
    await expect.poll(() => readCover(green)).toBe(true);
    expect(networkRequests).toBe(1);
  } finally {
    release();
  }
});

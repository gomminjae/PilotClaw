import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("opens the shared SwiftUI screen with the preview target's bundled data", async ({ page }, info) => {
  const exported = info.project.name.endsWith("-export");
  const title = page.getByRole("button", { name: "Switch fixture image", exact: true });
  const fixture = page.waitForResponse((response) => new URL(response.url()).pathname.endsWith("/Fixture%20Label.txt"));
  const started = performance.now();
  await openPreview(page, title, exported ? "/" : "/?app=ios");
  const seconds = ((performance.now() - started) / 1_000).toFixed(2);
  await test.info().attach("time-to-interactive", { body: `${seconds}s from navigation to visible control`, contentType: "text/plain" });
  console.log(`Time to first interactive control: ${seconds}s (${info.project.name})`);
  expect((await fixture).ok()).toBe(true);
  await expect(page.getByRole("button", { name: "Switch image", exact: true })).toHaveCount(0);

  const manifest = await page.request.get("./pkg/ios/images.json");
  expect(manifest.ok()).toBe(true);
  const { files } = await manifest.json();
  const asset = files.find(({ name }) => name === "Resources/PreviewArt/Alternate");
  expect(asset).toBeDefined();
  const alternate = page.waitForResponse((response) => new URL(response.url()).pathname.endsWith(asset.path));
  await title.click();
  expect((await alternate).ok()).toBe(true);
  const cdp = await page.context().newCDPSession(page);
  await expect.poll(() => canvasPixels(page, [[160, 188]], cdp)).toEqual([[255, 255, 0]]);
  await expect(title).toBeInViewport();
});

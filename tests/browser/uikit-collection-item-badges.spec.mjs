import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("places anchored badges near cells and keeps an overhanging badge visible while its cell scrolls out", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const label = (name) => page.getByText(name, { exact: true });
  const viewport = page.locator(".scroll-viewport[data-axis=vertical]");
  await openPreview(page, button("Card 1"));
  const cdp = await page.context().newCDPSession(page);
  await expect(label("Badge 1")).toBeVisible();
  await expect.poll(() => canvasPixels(page, [[296, 90]], cdp)).toEqual([[0, 191, 255]]);

  await viewport.hover();
  await page.mouse.wheel(0, 62);
  await expect(button("Card 1")).toHaveCount(0);
  await expect(button("Card 2")).toBeInViewport();
  await expect(label("Tag 1")).toBeVisible();
  await expect.poll(() => canvasPixels(page, [[286, 96]], cdp)).toEqual([[255, 191, 0]]);

  await button("Jump to card").click();
  await expect(label("Found offscreen badge")).toBeVisible();
  await expect(button("Card 31")).toBeInViewport();
  await expect(label("Badge 31")).toBeVisible();
  await expect(label("Badge 1")).toHaveCount(0);
});

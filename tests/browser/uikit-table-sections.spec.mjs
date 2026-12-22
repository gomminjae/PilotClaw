import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("lays out, pins, and reuses table section headers and footers", async ({ page }) => {
  const label = (name) => page.getByText(name, { exact: true });
  const button = (name) => page.getByRole("button", { name, exact: true });
  const viewport = page.locator(".scroll-viewport[data-axis=vertical]");
  await openPreview(page, button("Row 1.1"));
  const cdp = await page.context().newCDPSession(page);
  const pixels = (x, y) => canvasPixels(page, [[x, y]], cdp);
  await expect(label("Catalog introduction")).toBeVisible();
  await expect(label("Standard header")).toBeVisible();
  await expect(label("Section 1 footer")).toBeVisible();
  await expect.poll(() => pixels(16, 84)).toEqual([[255, 191, 0]]);

  await viewport.hover();
  await page.mouse.wheel(0, 140);
  await expect.poll(() => pixels(16, 84)).toEqual([[255, 255, 255]]);
  await expect(label("Standard header")).toBeVisible();

  await button("Jump to section").click();
  await expect(label("Custom section 5")).toBeVisible();
  await expect(label("Section 5 footer")).toBeVisible();
  await expect(button("Row 5.10")).toBeInViewport();
  await expect.poll(() => pixels(16, 84)).toEqual([[0, 191, 255]]);

  await viewport.hover();
  await page.mouse.wheel(0, 680);
  await expect(label("Custom section 6")).toBeVisible();
  await expect(label("Reused header")).toBeVisible();
  await expect.poll(() => pixels(16, 84)).toEqual([[0, 191, 255]]);

  await button("Reload sections").click();
  await expect(label("Reloaded one section")).toBeVisible();
  await expect(label("Catalog introduction")).toBeVisible();
  await expect(label("Standard header")).toBeVisible();
  await expect(label("End of catalog")).toBeVisible();
  await expect(label("Custom section 6")).toHaveCount(0);
});

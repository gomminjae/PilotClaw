import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("pins and reuses supplementary collection views across sections and layouts", async ({ page }) => {
  const label = (name) => page.getByText(name, { exact: true });
  const button = (name) => page.getByRole("button", { name, exact: true });
  const viewport = page.locator(".scroll-viewport[data-axis=vertical]");
  await openPreview(page, button("Item 1"));
  const cdp = await page.context().newCDPSession(page);
  const topPixel = () => canvasPixels(page, [[16, 82]], cdp);
  const expectCatalog = () => expect.poll(topPixel).toEqual([[0, 191, 255]]);
  await expect(label("Catalog section 1")).toBeVisible();
  await expectCatalog();
  await expect(button("Item 1")).toBeInViewport();

  await viewport.hover();
  await page.mouse.wheel(0, 140);
  await expect(button("Item 8")).toBeInViewport();
  await expect(label("Catalog section 1")).toBeVisible();
  await expectCatalog();

  await button("Jump").click();
  await expect(button("Item 409")).toBeInViewport();
  await expect(label("Catalog section 5")).toBeVisible();
  await expect(label("Reused header")).toBeVisible();
  await expectCatalog();

  await viewport.hover();
  await page.mouse.wheel(0, 280);
  await expect(label("Footer 5")).toBeVisible();

  await button("Use flow").click();
  await expect(label("Flow section 1")).toBeVisible();
  await expect(label("Catalog section 5")).toHaveCount(0);
  await expect.poll(topPixel).toEqual([[0, 255, 191]]);
  await expect.poll(() => canvasPixels(page, [[16, 108]], cdp)).toEqual([[0, 255, 191]]);

  await button("Reload").click();
  await expect(label("Flow section 1")).toBeVisible();
  await expect(label("Footer 1")).toBeVisible();
  await expect(button("Item 3")).toBeInViewport();
  await expect(button("Item 4")).toHaveCount(0);
});

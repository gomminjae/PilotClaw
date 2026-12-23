import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("lays out grouped tables and scrolls their headers away with the rows", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const label = (name) => page.getByText(name, { exact: true });
  const tables = page.locator(".scroll-viewport[data-axis=vertical]");
  const grouped = tables.nth(0);
  const inset = tables.nth(1);
  const scroll = (table) => table.evaluate((element) => element.scrollTop);
  await openPreview(page, button("Inset 1.1"));

  const plainRow = await button("Grouped 1.1").boundingBox();
  const insetRow = await button("Inset 1.1").boundingBox();
  expect(insetRow.width).toBeLessThan(plainRow.width - 36);
  const cdp = await page.context().newCDPSession(page);
  const pixels = (points) => canvasPixels(page, points, cdp);
  const groupBackground = [242, 242, 247];
  const rowBackground = [255, 255, 255];
  // Full-width row, inset gutter, rounded corner, and inset row interior.
  await expect.poll(() => pixels([[14, 120], [176, 120], [190, 106], [200, 120]]))
    .toEqual([rowBackground, groupBackground, groupBackground, rowBackground]);

  await button("Inset 1.1").click({ position: { x: insetRow.width - 6, y: 20 } });
  await expect(label("Selected Inset 1.1")).toBeVisible();
  await expect.poll(() => pixels([[190, 106], [200, 120]]))
    .toEqual([groupBackground, [209, 209, 214]]);

  await inset.hover();
  await page.mouse.wheel(0, 165);
  await expect.poll(() => scroll(inset)).toBeGreaterThan(140);
  await expect(label("Inset section 1")).toHaveCount(0);
  await expect(label("Grouped section 1")).toBeVisible();
  expect(await scroll(grouped)).toBe(0);

  await button("Next group").click();
  await expect(button("Inset 2.1")).toBeInViewport();
  await expect(label("Inset section 2")).toBeVisible();
  await button("Back to top").click();
  await expect(button("Inset 1.1")).toBeInViewport();
});

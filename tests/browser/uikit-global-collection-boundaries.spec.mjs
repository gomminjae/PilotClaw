import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("fits global and section collection boundaries and preserves the end of the scroll range", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const row = button("Row 1.1");
  await openPreview(page, row);
  const cdp = await page.context().newCDPSession(page);
  const pixel = (y) => canvasPixels(page, [[17, y]], cdp);
  await expect(page.getByText("Entire collection", { exact: true })).toBeVisible();
  await expect.poll(() => pixel(118)).toEqual([[255, 191, 0]]);
  await expect.poll(() => pixel(136)).toEqual([[0, 191, 255]]);
  const original = await row.boundingBox();

  await button("Expand").click();
  await expect.poll(() => pixel(155)).toEqual([[255, 191, 0]]);
  await expect.poll(async () => (await row.boundingBox()).y).toBeGreaterThan(original.y + 30);
  const expanded = await row.boundingBox();

  await button("Narrow").click();
  await expect.poll(async () => (await row.boundingBox()).y).toBeGreaterThan(expanded.y + 12);

  await button("End").click();
  await expect(page.getByText("End of collection", { exact: true })).toBeVisible();
  await expect.poll(() => pixel(330)).toEqual([[0, 255, 191]]);
  await expect.poll(() => pixel(82)).toEqual([[255, 191, 0]]);
  await expect(button("Row 3.12")).toBeInViewport();
});

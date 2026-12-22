import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

const button = (page, name) => page.getByRole("button", { name, exact: true });
const label = (page, name) => page.getByText(name, { exact: true });

async function canvasRegion(page, cdp, row, offsets) {
  const canvas = page.locator("#preview");
  const [frame, box, logical] = await Promise.all([
    canvas.boundingBox(),
    row.boundingBox(),
    canvas.evaluate(({ dataset }) => [Number(dataset.logicalWidth), Number(dataset.logicalHeight)]),
  ]);
  const points = offsets.map(([x, y]) => [
    (box.x - frame.x + x) * logical[0] / frame.width,
    (box.y - frame.y + y) * logical[1] / frame.height,
  ]);
  return canvasPixels(page, points, cdp);
}

async function hasTrailingColor(page, cdp, row, color) {
  const { width, height } = await row.boundingBox();
  const offsets = Array.from({ length: 50 }, (_, index) => [
    width - 16 - 2 * (index % 10), height / 2 - 4 + 2 * Math.floor(index / 10),
  ]);
  const pixels = await canvasRegion(page, cdp, row, offsets);
  return pixels.some((pixel) => pixel.every((channel, index) => Math.abs(channel - color[index]) < 16));
}

test("fits content beside trailing accessories and keeps the accessory area tappable", async ({ page }) => {
  const disclosure = button(page, "Open details");
  const checked = button(page, "Completed");
  const multiline = button(page, "Multiline row with accessories");
  const without = button(page, "Multiline row without accessories");
  const hidden = button(page, "Hidden checkmark");
  await openPreview(page, disclosure);
  const cdp = await page.context().newCDPSession(page);

  const short = await disclosure.boundingBox();
  expect(short.height).toBeCloseTo(44, 0);
  expect((await checked.boundingBox()).y).toBeCloseTo(short.y + short.height, 0);
  expect((await multiline.boundingBox()).height).toBeGreaterThan((await without.boundingBox()).height);
  await expect.poll(() => hasTrailingColor(page, cdp, disclosure, [255, 0, 255])).toBe(true);
  await expect.poll(() => hasTrailingColor(page, cdp, checked, [0, 191, 0])).toBe(true);
  await expect.poll(() => hasTrailingColor(page, cdp, hidden, [0, 122, 255])).toBe(false);

  await page.mouse.click(short.x + short.width - 24, short.y + short.height / 2);
  await expect(label(page, "Selected 1.1")).toBeVisible();
  const check = await checked.boundingBox();
  await page.mouse.click(check.x + check.width - 28, check.y + check.height / 2);
  await expect(label(page, "Selected 1.2")).toBeVisible();

  await button(page, "Edit list").click();
  await expect.poll(() => hasTrailingColor(page, cdp, disclosure, [255, 0, 255])).toBe(false);
  await expect.poll(() => hasTrailingColor(page, cdp, checked, [163, 163, 163])).toBe(true);
  await button(page, "Finish editing").click();
  await expect.poll(() => hasTrailingColor(page, cdp, disclosure, [255, 0, 255])).toBe(true);
});

test("lays out grouped and inset sections, with supplementary views and reuse", async ({ page }) => {
  const disclosure = button(page, "Open details");
  const wrapped = button(page, "Multiline row with accessories");
  await openPreview(page, disclosure);
  const cdp = await page.context().newCDPSession(page);
  const plain = await disclosure.boundingBox();
  await expect.poll(() => canvasRegion(page, cdp, disclosure, [[120, plain.height - 0.5]])).toEqual([
    [209, 209, 214],
  ]);

  await button(page, "Mixed lists").click();
  await expect(label(page, "Inset group header")).toBeVisible();
  const grouped = await disclosure.boundingBox();
  const inset = await wrapped.boundingBox();
  expect(grouped.x).toBeCloseTo(plain.x, 0);
  expect(grouped.width).toBeCloseTo(plain.width, 0);
  expect(grouped.y).toBeGreaterThan(plain.y);
  expect(inset.x).toBeCloseTo(grouped.x + 20, 0);
  expect(inset.width).toBeCloseTo(grouped.width - 40, 0);
  await expect.poll(() => canvasRegion(page, cdp, disclosure, [[120, grouped.height - 0.5]])).toEqual([
    [255, 255, 255],
  ]);
  await expect.poll(() => canvasRegion(page, cdp, wrapped, [[-4, 16], [4, 16], [1, 1]])).toEqual([
    [191, 223, 255], [255, 255, 255], [191, 223, 255],
  ]);

  await button(page, "Last row").click();
  const last = button(page, "Item 20");
  await expect(last).toBeInViewport();
  await expect(disclosure).toHaveCount(0);
  await expect.poll(() => hasTrailingColor(page, cdp, last, [255, 0, 255])).toBe(false);
  await last.click();
  await expect(label(page, "Selected 2.20")).toBeVisible();
  const viewport = page.locator(".scroll-viewport[data-axis=vertical]");
  await viewport.hover();
  await page.mouse.wheel(0, 220);
  await expect.poll(async () => {
    const [row, scroll] = await Promise.all([last.boundingBox(), viewport.boundingBox()]);
    return scroll.y + scroll.height - (row.y + row.height);
  }).toBeGreaterThan(28);
  await expect(label(page, "Inset group footer")).toBeVisible();

  await button(page, "Plain lists").click();
  await expect(disclosure).toBeInViewport();
  await expect(label(page, "Inset group header")).toHaveCount(0);
  await expect.poll(() => hasTrailingColor(page, cdp, disclosure, [255, 0, 255])).toBe(true);
});

import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

const layouts = [
  { width: 350, columns: [[12, 62], [84, 121], [217, 121]] },
  { width: 520, columns: [[12, 62], [84, 133.33], [229.33, 133.33], [374.67, 133.33]] },
];

for (const { width, columns } of layouts) {
  test(`SwiftUI lays out and scrolls image cards at ${width} points`, async ({ page }) => {
    const card = (item) => page.getByRole("button", { name: `Card ${item}`, exact: true });
    await openPreview(page, card(1), `/?app=ios&width=${width}&height=240`);

    const canvas = page.locator("#preview");
    const viewport = page.locator("#scroll-viewport");
    const origin = await canvas.boundingBox();
    for (const [index, [left, columnWidth]] of columns.entries()) {
      const bounds = await card(index + 1).boundingBox();
      expect(bounds.x - origin.x).toBeCloseTo(left, 0);
      expect(bounds.width).toBeCloseTo(columnWidth, 0);
      expect(bounds.y - origin.y).toBeCloseTo(48, 0);
      expect(bounds.height).toBeCloseTo(72, 0);
    }
    const nextRow = await card(columns.length + 1).boundingBox();
    expect(nextRow.y - origin.y).toBeCloseTo(134.5, 0);

    expect(await colorAt(canvas, 16, 12)).toEqual([36, 46, 77]);
    expect(await colorAt(canvas, 15, 53)).toEqual([23, 92, 107]);
    expect(await colorAt(canvas, 43, 76)).not.toEqual([23, 92, 107]);

    await viewport.hover();
    const scrollOffset = 258;
    await page.mouse.wheel(0, scrollOffset);
    await expect.poll(() => viewport.evaluate((view) => view.scrollTop)).toBeCloseTo(scrollOffset, 0);
    const item = 3 * columns.length + 1;
    const visible = await card(item).boundingBox();
    expect(visible.y - origin.y).toBeCloseTo(49.5, 0);
    expect(await colorAt(canvas, 16, 12)).toEqual([36, 46, 77]);
    await page.mouse.click(visible.x + 3, visible.y + 4);
    await expect(page.getByText(`Selected card ${item}`, { exact: true })).toBeAttached();
    await expect.poll(() => colorAt(canvas, 15, 53)).toEqual([79, 51, 115]);
    expect(await viewport.evaluate((view) => view.scrollTop)).toBeCloseTo(scrollOffset, 0);

    await card(item + 1).focus();
    await page.keyboard.press("Space");
    await expect(page.getByText(`Selected card ${item + 1}`, { exact: true })).toBeAttached();
  });
}

async function colorAt(canvas, x, y) {
  const pixels = await canvas.screenshot();
  return canvas.page().evaluate(async ({ base64, x, y }) => {
    const bytes = Uint8Array.from(atob(base64), (value) => value.charCodeAt(0));
    const image = await createImageBitmap(new Blob([bytes], { type: "image/png" }));
    const context = new OffscreenCanvas(image.width, image.height).getContext("2d");
    context.drawImage(image, 0, 0);
    return Array.from(context.getImageData(x, y, 1, 1).data.slice(0, 3));
  }, { base64: pixels.toString("base64"), x, y });
}

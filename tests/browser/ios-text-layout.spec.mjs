import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

async function canvasRegions(page, colors) {
  const png = await page.locator("#preview").screenshot();
  return page.evaluate(async ({ png, colors }) => {
    const bytes = Uint8Array.from(atob(png), (value) => value.charCodeAt(0));
    const bitmap = await createImageBitmap(new Blob([bytes], { type: "image/png" }));
    const { width, height } = bitmap;
    const context = new OffscreenCanvas(width, height).getContext("2d");
    context.drawImage(bitmap, 0, 0);
    const pixels = context.getImageData(0, 0, width, height).data;
    const rgb = (x, y) => {
      const start = 4 * (y * width + x);
      return [pixels[start], pixels[start + 1], pixels[start + 2]];
    };
    const regions = colors.map((color) => {
      let left = width, right = -1, top = height, bottom = -1;
      for (let y = 0; y < height; y++) {
        for (let x = 0; x < width; x++) {
          if (!rgb(x, y).every((value, channel) => value === color[channel])) continue;
          left = Math.min(left, x);
          right = Math.max(right, x);
          top = Math.min(top, y);
          bottom = Math.max(bottom, y);
        }
      }
      const inkRows = (from, to) => {
        const rows = [];
        for (let y = top; y <= bottom; y++) {
          for (let x = left + from; x < Math.min(left + to, right + 1); x++) {
            if (!rgb(x, y).every((value) => value < 100)) continue;
            rows.push(y);
            break;
          }
        }
        return rows;
      };
      return {
        width: right - left + 1,
        height: bottom - top + 1,
        leftInkRows: inkRows(0, Math.round(24 * width / 390)),
        rightInkRows: inkRows(Math.round(33 * width / 390), Math.round(68 * width / 390)),
      };
    });
    return { regions, scale: width / 390 };
  }, { png: png.toString("base64"), colors });
}

test("draws mixed-size text inline with one accessible label", async ({ page }) => {
  const text = page.getByText("Date: 2026", { exact: true });
  await openPreview(page, text, "/?app=ios&width=390&height=400");
  await expect(text).toHaveCount(1);
  const { regions: [label], scale } = await canvasRegions(page, [[255, 255, 0]]);
  expect(label.leftInkRows.length / scale).toBeGreaterThan(4);
  expect((label.rightInkRows.length - label.leftInkRows.length) / scale).toBeGreaterThan(5);
  expect(Math.abs(label.leftInkRows.at(-1) - label.rightInkRows.at(-1)) / scale).toBeLessThanOrEqual(2);
});

test("applies scoped line limits and uses the ideal size on each fixed axis", async ({ page }) => {
  const one = page.getByText("가나다라마바사아자차카타파하", { exact: true });
  const two = page.getByText("알렌 수학 실전 문제집과 한 권으로 끝내는 완전한 해설", { exact: true });
  const ideal = page.getByText("2026 수능 대비 실전 모의고사", { exact: true });
  await openPreview(page, one, "/?app=ios&width=390&height=400");
  await expect(two).toBeVisible();
  await expect(ideal).toBeVisible();
  const { regions: [a, b, c], scale } = await canvasRegions(page, [[255, 0, 0], [0, 255, 0], [0, 0, 255]]);
  expect(a.height).toBeGreaterThan(0);
  // Font fallback and pixel rounding can change the height of an individual line.
  expect(b.height / a.height).toBeGreaterThan(1.75);
  expect(b.height / a.height).toBeLessThan(2.25);
  expect(b.width / scale).toBeLessThanOrEqual(120);
  expect(Math.abs(c.height - a.height) / scale).toBeLessThanOrEqual(4);
  expect(c.width / scale).toBeGreaterThan(120);
});

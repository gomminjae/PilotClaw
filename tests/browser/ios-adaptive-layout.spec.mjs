import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

for (const [width, compact] of [[390, true], [800, false]]) {
  test(`uses the ${width}-point size class and keeps state and focus when AnyLayout switches axes`, async ({ page }) => {
    const start = page.getByRole("button", { name: "Count: 0", exact: true });
    await openPreview(page, start, `/?app=ios&width=${width}&height=560`);
    const other = page.getByRole("button", { name: "Other action", exact: true });
    const canvas = await page.locator("#preview").boundingBox();
    const scale = canvas.width / width;

    async function checkArrangement(counter, stacked) {
      const [first, second] = await Promise.all([counter.boundingBox(), other.boundingBox()]);
      if (stacked) {
        expect(first.x).toBeCloseTo(second.x);
        expect((second.y - first.y - first.height) / scale).toBeCloseTo(7.5, 1);
      } else {
        expect(first.y + first.height).toBeCloseTo(second.y + second.height);
        expect((second.x - first.x - first.width) / scale).toBeCloseTo(7.5, 1);
      }
    }

    await checkArrangement(start, compact);
    await start.click();
    const updated = page.getByRole("button", { name: "Count: 1", exact: true });
    await expect(updated).toBeFocused();
    await page.getByRole("button", { name: "Change arrangement" }).evaluate((button) => button.click());
    await expect.poll(async () => {
      const [first, second] = await Promise.all([updated.boundingBox(), other.boundingBox()]);
      return Math.abs(first.x - second.x) < 1;
    }).toBe(!compact);
    await checkArrangement(updated, !compact);
    await expect(updated).toBeFocused();
    await page.keyboard.press("Enter");
    await expect(page.getByRole("button", { name: "Count: 2", exact: true })).toBeVisible();
  });
}

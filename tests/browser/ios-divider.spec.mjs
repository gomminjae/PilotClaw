import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

for (const [deviceScaleFactor, colorScheme, separator] of [
  [1, "light", [198, 198, 200]],
  [2, "dark", [152, 152, 155]],
  [3, "light", [198, 198, 200]],
]) {
  test.describe(`Divider at ${deviceScaleFactor}× in ${colorScheme} appearance`, () => {
    test.use({ deviceScaleFactor, colorScheme });

    test("draws padded, one-pixel lines and leaves list controls interactive", async ({ page }) => {
      const button = (name, count = 0) => page.getByRole("button", { name: `${name}: ${count}`, exact: true });
      const top = button("Top");
      const left = button("Left");
      const right = button("Right");
      const overlay = button("Overlay");
      const canvas = page.locator("#preview");
      const viewport = page.locator('#scroll-viewport[data-axis="vertical"]');
      await openPreview(page, top, "/?width=232&height=220");
      await expect(canvas).toHaveAttribute("width", String(232 * deviceScaleFactor));
      await expect(page.getByRole("separator")).toHaveCount(0);
      await expect(page.getByRole("button")).toHaveCount(4);

      const [surface, upper, leading, trailing, overlaid] = await Promise.all(
        [canvas, top, left, right, overlay].map((locator) => locator.boundingBox()),
      );
      const pixel = 1 / deviceScaleFactor;
      expect(leading.y - (upper.y + upper.height)).toBeCloseTo(pixel, 1);
      expect(trailing.x - (leading.x + leading.width)).toBeCloseTo(pixel, 1);

      const x = upper.x - surface.x;
      const horizontal = leading.y - surface.y - pixel / 2;
      const vertical = trailing.x - surface.x - pixel / 2;
      const y = leading.y - surface.y;
      const overlayCenter = overlaid.y - surface.y + overlaid.height / 2 + pixel / 2;
      const white = [255, 255, 255];
      const points = [
        [x + 13, horizontal], [x + 187, horizontal],
        [x + 11, horizontal], [x + 189, horizontal],
        [x + 13, horizontal - pixel], [x + 13, horizontal + pixel],
        [vertical, y + 7], [vertical, y + 33],
        [vertical, y + 5], [vertical, y + 35],
        [vertical - pixel, y + 7], [vertical + pixel, y + 7],
        [x + 40, overlayCenter], [x + 40, overlayCenter - pixel], [x + 40, overlayCenter + pixel],
      ];
      const expected = [
        separator, separator, white, white, white, white,
        separator, separator, white, white, white, white,
        separator, white, white,
      ];
      await expect.poll(async () => {
        const pixels = await canvasPixels(page, points);
        return pixels.map((actual, index) =>
          actual.every((channel, i) => Math.abs(channel - expected[index][i]) <= 2) ? "matches" : actual);
      }).toEqual(points.map(() => "matches"));

      // Click through a Divider overlay as well as on each side of the stack dividers.
      await page.mouse.click(overlaid.x + 40, surface.y + overlayCenter);
      await expect(button("Overlay", 1)).toBeVisible();
      await left.click();
      await right.click();
      await expect(button("Left", 1)).toBeVisible();
      await expect(button("Right", 1)).toBeVisible();
      await top.focus();
      await page.keyboard.press("Tab");
      await expect(button("Left", 1)).toBeFocused();
      await page.keyboard.press("Shift+Tab");
      await page.keyboard.press("Enter");
      await expect(button("Top", 1)).toBeVisible();

      const scrollTop = () => viewport.evaluate((element) => element.scrollTop);
      await viewport.hover();
      await page.mouse.wheel(0, 800);
      await expect.poll(scrollTop).toBeGreaterThan(0);
      await expect(button("Overlay", 1)).not.toBeInViewport();
      await page.mouse.wheel(0, -800);
      await expect.poll(scrollTop).toBe(0);
      await expect(button("Overlay", 1)).toBeInViewport();
      await expect(page.getByText(/^Preview failed:/)).toHaveCount(0);
    });
  });
}

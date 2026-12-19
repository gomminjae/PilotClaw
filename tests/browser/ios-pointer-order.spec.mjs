import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("foreground controls exclude sibling gestures while retaining their ancestors", async ({ page }) => {
  const popup = (counts) => page.getByText(counts, { exact: true });
  const fade = page.getByRole("button", { name: "Fade popup", exact: true });
  await openPreview(page, fade);
  const bounds = await page.locator("#preview").boundingBox();
  const tap = (x, y) => page.mouse.click(bounds.x + x * bounds.width / 320, bounds.y + y * bounds.height / 420);

  await tap(160, 84);
  await expect(popup("Popup 1/0 Circle 0/0")).toBeVisible();
  await fade.press("Enter");
  await expect(popup("Popup 2/0 Circle 0/0")).toBeVisible();
  await tap(60, 84);
  await expect(popup("Popup 2/1 Circle 0/0")).toBeVisible();

  await tap(160, 188);
  await expect(popup("Popup 2/1 Circle 1/0")).toBeVisible();
  await tap(105, 157);
  await expect(popup("Popup 2/1 Circle 1/1")).toBeVisible();

  await tap(96, 280);
  await expect(popup("Simultaneous 1/1 Priority 0/0")).toBeVisible();
  await tap(224, 280);
  await expect(popup("Simultaneous 1/1 Priority 0/1")).toBeVisible();
});

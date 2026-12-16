import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("a workspace app updates through a Swift module in another Xcode project", async ({ page }) => {
  const first = page.getByRole("button", { name: "Advance to 1", exact: true });
  await openPreview(page, first);
  await first.click();
  await expect(page.getByText("Score 1", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Advance to 2", exact: true }).click();
  await expect(page.getByText("Score 2", { exact: true })).toBeVisible();
});

import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("SwiftUI renders and updates through a chain of local Xcode modules", async ({ page }) => {
  const next = page.getByRole("button", { name: "Advance to 1", exact: true });
  await openPreview(page, next);
  await expect(page.getByText("Score 0", { exact: true })).toBeVisible();
  await next.click();
  await expect(page.getByRole("button", { name: "Advance to 2", exact: true })).toBeVisible();
  await expect(page.getByText("Score 1", { exact: true })).toBeVisible();
});

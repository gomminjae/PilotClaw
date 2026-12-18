import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("resolves Apple re-exports across source files and runs a delayed callback", async ({ page }) => {
  const check = page.getByRole("button", { name: "Check module exports" });
  await openPreview(page, check);
  await expect(page.getByText("Ready to check exports", { exact: true })).toBeVisible();
  await check.click();
  await expect(page.getByText("Exports verified: width 42, seconds 60", { exact: true })).toBeVisible();
});

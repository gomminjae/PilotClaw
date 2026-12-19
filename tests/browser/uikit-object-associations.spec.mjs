import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("UIKit associations preserve reference identity and lifetime on repeated runs", async ({ page }) => {
  const recheck = page.getByRole("button", { name: "Check associations again" });
  await openPreview(page, recheck);
  await expect(page.getByText("Association checks passed", { exact: true })).toBeVisible();
  await expect(page.getByText("Rechecks: 0", { exact: true })).toBeVisible();
  await recheck.click();
  await expect(page.getByText("Rechecks: 1", { exact: true })).toBeVisible();
  await recheck.click();
  await expect(page.getByText("Rechecks: 2", { exact: true })).toBeVisible();
});

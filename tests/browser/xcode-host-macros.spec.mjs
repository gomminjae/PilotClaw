import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("Xcode host macros expand in the framework and application", async ({ page }) => {
  const advance = page.getByRole("button", { name: "Advance macro count" });
  await openPreview(page, advance);
  await expect(page.getByText("Expanded 0", { exact: true })).toBeVisible();
  await advance.click();
  await expect(page.getByText("Expanded 1", { exact: true })).toBeVisible();
});

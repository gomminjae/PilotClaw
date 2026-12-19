import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("evaluates Foundation macros after changing a filter", async ({ page }) => {
  const changeFilter = page.getByRole("button", { name: "Change filter" });
  const find = page.getByText("Find", { exact: true });
  const other = page.getByText("Other", { exact: true });

  await openPreview(page, changeFilter, "/");
  await expect(find).toBeVisible();
  await expect(other).toHaveCount(0);

  await changeFilter.click();
  await expect(other).toBeVisible();
  await expect(find).toHaveCount(0);
});

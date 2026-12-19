import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("UIKit contains children and presents and dismisses controllers", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  await openPreview(page, button("Check containment"));
  await button("Check containment").click();
  await expect(page.getByText("Child appearances 1")).toBeVisible();
  await button("Remove child").click();
  await expect(page.getByText("Child removed")).toBeVisible();
  await button("Reattach child").click();
  await button("Check containment").click();
  await expect(page.getByText("Child appearances 2")).toBeVisible();

  await button("Present full screen").click();
  await expect(button("Check containment")).toHaveCount(0);
  await button("Dismiss modal").click();
  await expect(page.getByText("Modal dismissed")).toBeVisible();
  await button("Check containment").click();
  await expect(page.getByText("Child appearances 3")).toBeVisible();

  await button("Present sheet").click();
  await expect(button("Check containment")).toHaveCount(0);
  await button("Dismiss modal").click();
  await expect(page.getByText("Modal dismissed")).toBeVisible();
  await button("Check containment").click();
  await expect(page.getByText("Child appearances 3")).toBeVisible();
});

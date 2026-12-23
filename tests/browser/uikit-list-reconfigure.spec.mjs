import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("reconfigures visible cells and moves a diffable item while retaining hosted state and selection", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const table = button("Table setting 0");
  const collection = button("Collection setting 0");
  await openPreview(page, table);
  await table.click();
  await collection.click();
  await expect(button("Table setting 1")).toBeVisible();
  await expect(button("Collection setting 1")).toBeVisible();

  await button("Update settings").click();
  await expect(button("Table updated 1")).toBeInViewport();
  await expect(button("Collection updated 1")).toBeInViewport();
  await expect(page.getByText("Both selections retained", { exact: true })).toBeVisible();
  const neighbor = await button("Collection neighbor").boundingBox();
  const moved = await button("Collection updated 1").boundingBox();
  expect(moved.y).toBeGreaterThan(neighbor.y);
});

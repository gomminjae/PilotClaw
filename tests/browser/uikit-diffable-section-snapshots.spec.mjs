import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("expands hierarchical sections and retains collection selection through an insertion", async ({ page }) => {
  const item = (name) => page.getByRole("button", { name, exact: true });
  await openPreview(page, item("Forest"));
  await expect(item("Ridge")).toBeVisible();
  await expect(item("Field notes")).toBeVisible();
  await expect(item("Cedar")).toHaveCount(0);
  await expect(item("Needles")).toHaveCount(0);

  await item("Forest").click();
  await expect(item("Forest expanded")).toBeVisible();
  await expect(item("Cedar")).toBeVisible();
  await expect(item("Needles")).toHaveCount(0);
  await item("Pine").click();
  await expect(item("Needles")).toBeVisible();
  await item("Needles").click();
  await expect(page.getByText("Selection: Needles", { exact: true })).toBeVisible();

  await item("Insert a branch").click();
  await expect(item("Birch expanded")).toBeVisible();
  await expect(item("Bark")).toBeVisible();
  await expect(page.getByText("Selection: Needles", { exact: true })).toBeVisible();
  expect((await item("Bark").boundingBox()).y).toBeLessThan((await item("Cedar").boundingBox()).y);

  await item("Forest expanded").click();
  await expect(item("Birch expanded")).toHaveCount(0);
  await expect(item("Needles")).toHaveCount(0);
  await expect(item("Field notes")).toBeVisible();
  await item("Forest").click();
  await expect(item("Pine expanded")).toBeVisible();
  await expect(item("Needles")).toBeVisible();
  await expect(item("Bark")).toBeVisible();
});

import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("delivers a drag across the target boundary without activating the button", async ({ page }) => {
  const target = page.getByRole("button", { name: "Drag target", exact: true });
  await openPreview(page, target);
  await page.mouse.move(0, 0);
  await target.click();
  await expect(page.getByText("Taps 1", { exact: true })).toBeVisible();
  const bounds = await target.boundingBox();
  const x = bounds.x + bounds.width / 2;
  const y = bounds.y + bounds.height / 2;

  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x + 5, y);
  await expect(page.getByText("Drag 0", { exact: true })).toBeVisible();
  await page.mouse.move(x + 120, y, { steps: 4 });
  await expect(page.getByText("Drag 120", { exact: true })).toBeVisible();
  await page.mouse.up();
  await expect(page.getByText("Completed 120", { exact: true })).toBeVisible();
  await expect(page.getByText("Taps 1", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Counter 0", exact: true }).click();
  await expect(page.getByRole("button", { name: "Counter 1", exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Replace counter", exact: true }).click();
  await expect(page.getByRole("button", { name: "Counter 0", exact: true })).toBeVisible();
  await expect(page.getByText("Changes 1", { exact: true })).toBeVisible();
  await expect(page.getByText("Completed 0", { exact: true })).toBeVisible();
});

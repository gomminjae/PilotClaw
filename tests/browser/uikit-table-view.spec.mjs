import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("renders UIKit table cells on demand and supports scrolling, selection, and reload", async ({ page }) => {
  const row = (section, number) => page.getByRole("button", { name: `Section ${section} row ${number}`, exact: true });
  const requests = page.getByText(/^Cells requested /);
  const viewport = page.locator(".scroll-viewport[data-axis=vertical]");
  await openPreview(page, row(1, 1));
  await expect(requests).toHaveText("Cells requested 6");

  const firstRow = await row(1, 1).boundingBox();
  expect(firstRow).not.toBeNull();
  await row(1, 1).click({ position: { x: firstRow.width - 8, y: firstRow.height / 2 } });
  await expect(page.getByText("Selected 1.1", { exact: true })).toBeVisible();

  await viewport.hover();
  await page.mouse.wheel(0, 480);
  await expect(row(2, 7)).toBeInViewport();
  await expect(requests).toContainText("Reused cell");

  await page.getByRole("button", { name: "Jump to row 50" }).click();
  const target = row(2, 50);
  await expect(target).toBeInViewport();
  await target.focus();
  await page.keyboard.press("Enter");
  await expect(page.getByText("Selected 2.50", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Reload short table" }).click();
  await expect(page.getByText("Reloaded table", { exact: true })).toBeVisible();
  await expect(row(2, 50)).toHaveCount(0);
  await expect(row(1, 2)).toBeInViewport();
  await row(1, 2).click();
  await expect(page.getByText("Selected 1.2", { exact: true })).toBeVisible();
});

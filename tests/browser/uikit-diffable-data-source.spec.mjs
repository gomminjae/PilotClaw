import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("applies diffable item additions, removals, and moves to a UIKit table and grid", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const apply = button("Change both snapshots");
  await openPreview(page, apply);
  for (const prefix of ["List", "Grid"]) {
    await expect(button(prefix + " cedar")).toBeVisible();
    await expect(button(prefix + " oak")).toHaveCount(0);
  }
  await button("List ash").click();
  await button("Grid ash").click();
  await apply.click();
  await expect(page.getByText("Ash row 3 · List ash · Grid ash", { exact: true })).toBeVisible();
  for (const prefix of ["List", "Grid"]) {
    await expect(button(prefix + " cedar")).toHaveCount(0);
    await expect(button(prefix + " oak")).toBeVisible();
    await expect(button(prefix + " ash")).toBeVisible();
  }

  for (const prefix of ["List", "Grid"]) {
    const oak = await button(prefix + " oak").boundingBox();
    const ash = await button(prefix + " ash").boundingBox();
    expect(oak).not.toBeNull();
    expect(ash).not.toBeNull();
    expect(oak.y).toBeLessThan(ash.y);
  }
});

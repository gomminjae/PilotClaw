import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("lays out different UIKit sections, nested groups, and the visible items after resizing", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const first = button("Filter 1");
  const second = button("Filter 2");
  const resize = button("Change width");
  await openPreview(page, first);

  await expect.poll(async () => (await second.boundingBox()).y - (await first.boundingBox()).y).toBeCloseTo(0);
  expect((await second.boundingBox()).x).toBeGreaterThan((await first.boundingBox()).x);
  const [large, upper, lower] = await Promise.all(
    ["Tile 1", "Tile 2", "Tile 3"].map((name) => button(name).boundingBox())
  );
  expect(large.y).toBeCloseTo(upper.y);
  expect(large.height).toBeGreaterThan(upper.height);
  expect(upper.x).toBeCloseTo(lower.x);
  expect(lower.y).toBeGreaterThan(upper.y);

  await resize.click();
  await expect.poll(async () => (await second.boundingBox()).x - (await first.boundingBox()).x).toBeCloseTo(0);
  expect((await second.boundingBox()).y).toBeGreaterThan((await first.boundingBox()).y);

  await button("Jump to tile 37").click();
  await expect(button("Tile 37")).toBeInViewport();
  await button("Tile 37").click();
  await expect(page.getByText("Selected 2.37", { exact: true })).toBeVisible();
});

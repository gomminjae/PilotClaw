import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

const path = "/?app=ios&width=390&height=450";
const button = (page, name) => page.getByRole("button", { name, exact: true });
const item = (page, id) => button(page, `Collection item ${id}`);

async function swipe(page, row, distance) {
  const { x, y, width, height } = await row.boundingBox();
  const start = distance > 0 ? x + 10 : x + width - 10;
  await page.mouse.move(start, y + height / 2);
  await page.mouse.down();
  await page.mouse.move(start + distance, y + height / 2, { steps: 10 });
  await page.mouse.up();
}

test("collection list providers reveal and execute actions on the correct item", async ({ page }) => {
  await openPreview(page, item(page, 1), path);
  await swipe(page, item(page, 1), 75);
  await expect(button(page, "Flag 1")).toBeVisible();
  await expect(button(page, "Delete 1")).toHaveCount(0);
  await button(page, "Flag 1").click();
  await expect(page.getByText("Flagged 1")).toBeVisible();

  await swipe(page, item(page, 3), -85);
  await expect(button(page, "Hide row actions")).toHaveCount(0);
  await expect(page.getByText("Flagged 1")).toBeVisible();

  await swipe(page, item(page, 1), -245);
  await expect(button(page, "Delete 1")).toBeVisible();
  await expect(item(page, 1)).toBeVisible();
  await swipe(page, item(page, 2), -245);
  await expect(page.getByText("Deleted 2")).toBeVisible();
  await expect(item(page, 2)).toHaveCount(0);
  await expect(button(page, "Hide row actions")).toHaveCount(0);
  await item(page, 3).click();
  await expect(page.getByText("Selected 3")).toBeVisible();
});

test("only list rows have action disclosures and their swipe edges follow layout direction", async ({ page }) => {
  await openPreview(page, item(page, 1), path);
  const row = await item(page, 1).boundingBox();
  const disclosure = button(page, "Show row actions").first();
  expect((await disclosure.boundingBox()).y).toBeCloseTo(row.y, 0);
  expect((await disclosure.boundingBox()).x).toBeGreaterThan(row.x + row.width / 2);
  await button(page, "Mirror swipe edges").click();
  await expect.poll(async () => (await disclosure.boundingBox()).x).toBeLessThan(row.x + row.width / 2);
  await swipe(page, item(page, 1), -75);
  const flag = button(page, "Flag 1");
  await expect(flag).toBeVisible();
  expect((await flag.boundingBox()).x).toBeGreaterThan(row.x + row.width / 2);
  await button(page, "Hide row actions").click();
  await disclosure.focus();
  await page.keyboard.press("Enter");
  await expect(flag).toBeVisible();
  await expect(button(page, "Delete 1")).toBeVisible();
});

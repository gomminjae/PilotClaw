import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

const path = "/?app=ios&width=390&height=380";
const button = (page, name) => page.getByRole("button", { name, exact: true });
const label = (page, name) => page.getByText(name, { exact: true });

async function drag(page, source, target, origin) {
  const sourceButton = button(page, source);
  const targetButton = button(page, target);
  await sourceButton.click({ trial: true });
  await targetButton.click({ trial: true });
  const a = await sourceButton.boundingBox();
  const b = await targetButton.boundingBox();
  await page.mouse.move(a.x + a.width / 2, a.y + a.height / 2);
  await page.mouse.down();
  await expect(label(page, origin)).toBeVisible();
  await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2, { steps: 8 });
  await page.mouse.up();
}

test("UIKit list delegates receive source and destination paths and apply drops", async ({ page }) => {
  await openPreview(page, button(page, "Table Apple"), path);
  await drag(page, "Table Apple", "Collection Dates", "Dragging table");
  await expect(label(page, "Cancelled")).toBeVisible();
  await expect(button(page, "Collection Apple")).toHaveCount(0);
  await drag(page, "Table Apple", "Collection Carrot", "Dragging table");
  await expect(label(page, "Collection drop 0 from other view")).toBeVisible();
  await expect(button(page, "Collection Apple")).toBeVisible();
  await drag(page, "Collection Carrot", "Table Berry", "Dragging collection");
  await expect(label(page, "Table drop 1 from other view")).toBeVisible();
  await expect(button(page, "Table Carrot")).toBeVisible();
  await drag(page, "Table Berry", "Table Apple", "Dragging table");
  await expect(label(page, "Table drop 0 from 2")).toBeVisible();
  await expect(button(page, "Table Berry")).toHaveCount(1);
});

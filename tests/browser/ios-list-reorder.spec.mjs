import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

const path = "/?app=ios&width=390&height=460";
const button = (page, name) => page.getByRole("button", { name, exact: true });
const text = (page, name) => page.getByText(name, { exact: true });

test("onMove changes the original ForEach offsets by dragging and by keyboard", async ({ page }) => {
  await openPreview(page, button(page, "Apple"), path);
  const grip = button(page, "Move row 1 later");
  const from = await grip.boundingBox();
  const to = await button(page, "Carrot").boundingBox();
  await page.mouse.move(from.x + from.width / 2, from.y + from.height / 2);
  await page.mouse.down();
  await page.mouse.move(to.x + to.width / 2, to.y + to.height * 0.8, { steps: 8 });
  await page.mouse.up();
  await expect(text(page, "Berry, Carrot, Apple")).toBeVisible();
  await button(page, "Move row 3 earlier").focus();
  await page.keyboard.press("Enter");
  await expect(text(page, "Berry, Apple, Carrot")).toBeVisible();
});

test("a typed SwiftUI drop reports targeting and delivers the value in local coordinates", async ({ page }) => {
  await openPreview(page, text(page, "No drop"), path);
  const canvas = await page.locator("#preview").boundingBox();
  const point = (x, y) => ({ x: canvas.x + x * canvas.width / 390, y: canvas.y + y * canvas.height / 460 });
  const card = await button(page, "Fruit").boundingBox();
  const from = { x: card.x + card.width / 2, y: card.y + card.height / 2 };
  const to = { x: from.x + 125 * canvas.width / 390, y: from.y };
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  await expect(text(page, "Fruit lifted")).toBeVisible();
  await page.mouse.move(to.x, to.y, { steps: 8 });
  await expect(text(page, "Release here")).toBeVisible();
  const outside = point(18, 16);
  await page.mouse.move(outside.x, outside.y);
  await expect(text(page, "Drop fruit")).toBeVisible();
  await page.mouse.move(to.x, to.y, { steps: 8 });
  await page.mouse.up();
  await expect(text(page, "Dropped Fruit")).toBeVisible();
  await expect(text(page, "Drop fruit")).toBeVisible();
});

import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

const previewPath = "/?app=ios&width=390&height=640";
const status = (page, name, started = 0, completed = 0, state = "idle") =>
  page.getByText(`${name}: ${started} started, ${completed} completed, ${state}`, { exact: true });
const table = (page) => page.locator("#scroll-viewport");
const scrollTop = (viewport) => viewport.evaluate((element) => element.scrollTop);

async function pointIn(viewport, y) {
  const bounds = await viewport.boundingBox();
  return { x: bounds.x + bounds.width / 2, y: bounds.y + y };
}

async function drag(page, { x, y }, dx, dy) {
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x + dx, y + dy, { steps: 10 });
  await page.mouse.up();
}

test("table refresh requires a downward pull from the top and keeps the scroll offset", async ({ page }) => {
  const viewport = table(page);
  const progress = page.getByRole("progressbar");
  await openPreview(page, status(page, "Table"), previewPath);
  await page.getByRole("button", { name: "Jump table to 120" }).click();
  await expect.poll(() => scrollTop(viewport)).toBe(120);
  await expect(viewport).not.toHaveAttribute("data-pull-at-top", "");

  const start = await pointIn(viewport, 24);
  await drag(page, start, 0, 105);
  await expect(status(page, "Table")).toBeVisible();
  await viewport.hover();
  await page.mouse.wheel(0, -1000);
  await expect.poll(() => scrollTop(viewport)).toBe(0);
  await expect(viewport).toHaveAttribute("data-pull-at-top", "");
  await drag(page, start, 120, 75);
  await drag(page, start, 0, 30);
  await expect(status(page, "Table")).toBeVisible();
  await expect(progress).toHaveCount(0);

  await page.mouse.move(start.x, start.y);
  await page.mouse.down();
  await page.mouse.move(start.x, start.y + 40, { steps: 6 });
  await expect(progress).toBeVisible();
  await expect(progress).toHaveAttribute("aria-valuenow", /\d/);
  expect(await canvasPixels(page, [[182, 119]])).toEqual([[245, 245, 250]]);
  await page.mouse.move(start.x, start.y + 105, { steps: 6 });
  await page.mouse.up();
  await expect(status(page, "Table", 1, 0, "refreshing")).toBeVisible();
  await expect(progress).toBeVisible();
  await expect(progress).not.toHaveAttribute("aria-valuenow", /\d/);

  await drag(page, start, 0, 105);
  await expect(status(page, "Table", 1, 0, "refreshing")).toBeVisible();
  await page.mouse.wheel(0, 120);
  await expect.poll(() => scrollTop(viewport)).toBe(120);
  await expect(status(page, "Table", 1, 1)).toBeVisible();
  await expect(progress).toHaveCount(0);
  await expect(page.getByText("Table offset: 120", { exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Row 4, batch 1", exact: true })).toBeInViewport();

  await page.mouse.wheel(0, -1000);
  await expect.poll(() => scrollTop(viewport)).toBe(0);
  await drag(page, start, 0, 105);
  await expect(status(page, "Table", 2, 1, "refreshing")).toBeVisible();
  await expect(status(page, "Table", 2, 2)).toBeVisible();
});

test("programmatic refresh changes progress without sending an action or moving the table", async ({ page }) => {
  await openPreview(page, status(page, "Table"), previewPath);
  const viewport = table(page);
  const toggle = page.getByRole("button", { name: "Begin or end refresh" });
  await page.getByRole("button", { name: "Jump table to 120" }).click();
  await expect.poll(() => scrollTop(viewport)).toBe(120);
  await toggle.click();
  await expect(status(page, "Table", 0, 0, "refreshing")).toBeVisible();
  await expect(page.getByRole("progressbar")).toBeVisible();
  await expect.poll(() => scrollTop(viewport)).toBe(120);
  await toggle.click();
  await expect(status(page, "Table")).toBeVisible();
  await expect(page.getByRole("progressbar")).toHaveCount(0);
  await expect.poll(() => scrollTop(viewport)).toBe(120);
});

test("touch scrolls the table and refreshes short UIKit content only on release", async ({ page }) => {
  await openPreview(page, status(page, "Short"), previewPath);
  const viewport = table(page);
  const short = page.locator(".scroll-viewport").filter({ has: page.getByText("Short content", { exact: true }) });
  const cdp = await page.context().newCDPSession(page);
  await cdp.send("Emulation.setTouchEmulationEnabled", { enabled: true });
  const touch = (type, point) => cdp.send("Input.dispatchTouchEvent", { type, touchPoints: point ? [point] : [] });
  const slide = async ({ x, y }, distance) => {
    await touch("touchStart", { x, y });
    for (let step = 1; step <= 10; step++) {
      await touch("touchMove", { x, y: y + distance * step / 10 });
    }
  };

  await slide(await pointIn(viewport, 212), -170);
  await touch("touchEnd");
  await expect.poll(() => scrollTop(viewport)).toBeGreaterThan(40);
  await expect(status(page, "Table")).toBeVisible();

  const progress = page.getByRole("progressbar");
  const start = await pointIn(short, 15);
  await slide(start, 104);
  await expect(progress).toBeVisible();
  await expect(status(page, "Short")).toBeVisible();
  await touch("touchCancel");
  await expect(progress).toHaveCount(0);
  await expect(status(page, "Short")).toBeVisible();

  await slide(start, 104);
  await touch("touchEnd");
  await expect(status(page, "Short", 1, 0, "refreshing")).toBeVisible();
  await expect(progress).toBeVisible();
  await expect(status(page, "Short", 1, 1)).toBeVisible();
  await expect(progress).toHaveCount(0);
  await expect.poll(() => scrollTop(short)).toBe(0);
  await expect(status(page, "Table")).toBeVisible();
});

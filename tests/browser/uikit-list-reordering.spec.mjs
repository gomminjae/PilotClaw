import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

const path = "/?app=ios&width=390&height=680";
const button = (page, name) => page.getByRole("button", { name, exact: true });
const label = (page, name) => page.getByText(name, { exact: true });

async function midpoint(locator) {
  const { x, y, width, height } = await locator.boundingBox();
  return { x: x + width / 2, y: y + height / 2 };
}

async function moveRow(page, grip, destination) {
  const from = await midpoint(grip);
  const to = await midpoint(destination);
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  await page.mouse.move(from.x, to.y, { steps: 8 });
}

test("editing reorders table rows once and respects the delegate's destination", async ({ page }) => {
  await openPreview(page, label(page, "Table ABC (0)"), path);
  const handle = button(page, "Reorder Table A");
  await expect(handle).toHaveCount(0);
  await button(page, "Toggle editing").click();
  await expect(handle).toBeVisible();
  await expect(button(page, "Reorder Table Locked")).toHaveCount(0);

  await moveRow(page, handle, button(page, "Table Locked"));
  await page.mouse.up();
  await expect(label(page, "Table ABC (0)")).toBeVisible();

  const target = await midpoint(button(page, "Table C"));
  await moveRow(page, handle, button(page, "Table C"));
  await expect.poll(async () => (await midpoint(handle)).y - target.y).toBeCloseTo(0, 0);
  await expect(label(page, "Table ABC (0)")).toBeVisible();
  await page.mouse.up();
  await expect(label(page, "Table BCA (1)")).toBeVisible();
  await expect.poll(async () => (await midpoint(button(page, "Table A"))).y)
    .toBeGreaterThan((await midpoint(button(page, "Table C"))).y);

  await handle.focus();
  await page.keyboard.press("Enter");
  await expect(button(page, "Move Table A later")).toBeDisabled();
  await button(page, "Move Table A earlier").focus();
  await page.keyboard.press("Enter");
  await expect(label(page, "Table BAC (2)")).toBeVisible();
});

test("collection list handles preserve diffable order on cancellation and deliver a transaction on drop", async ({ page }) => {
  await openPreview(page, label(page, "List ABC (0)"), path);
  await button(page, "Toggle editing").click();
  const handle = button(page, "Reorder List A");
  await expect(handle).toBeVisible();
  await expect(button(page, "Reorder List Locked")).toHaveCount(0);

  const cdp = await page.context().newCDPSession(page);
  const from = await midpoint(handle);
  const to = await midpoint(button(page, "List C"));
  await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [from] });
  await cdp.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [{ x: from.x, y: to.y }] });
  await expect.poll(async () => (await midpoint(handle)).y - to.y).toBeCloseTo(0, 0);
  await cdp.send("Input.dispatchTouchEvent", { type: "touchCancel", touchPoints: [] });
  await expect.poll(async () => (await midpoint(handle)).y - from.y).toBeCloseTo(0, 0);
  await expect(label(page, "List ABC (0)")).toBeVisible();

  await moveRow(page, handle, button(page, "List C"));
  await page.mouse.up();
  await expect(label(page, "List BCA (1)")).toBeVisible();
  await expect.poll(async () => (await midpoint(button(page, "List A"))).y)
    .toBeGreaterThan((await midpoint(button(page, "List C"))).y);
});

test("a standard UIKit long press moves a Flow Layout item with the interactive movement APIs", async ({ page }) => {
  await openPreview(page, label(page, "Grid 123"), path);
  const first = await midpoint(button(page, "Grid 1"));
  const last = await midpoint(button(page, "Grid 3"));
  await page.mouse.move(first.x, first.y);
  await page.mouse.down();
  await page.waitForTimeout(290);
  await page.mouse.move(last.x, last.y, { steps: 8 });
  await expect.poll(async () => (await midpoint(button(page, "Grid 1"))).x - last.x).toBeCloseTo(0, 0);
  await expect(label(page, "Grid 123")).toBeVisible();
  await page.mouse.up();
  await expect(label(page, "Grid 231")).toBeVisible();
});

test("holding a reorder handle at the viewport edge scrolls to offscreen items", async ({ page }) => {
  await openPreview(page, label(page, "List ABC (0)"), path);
  await button(page, "Toggle editing").click();
  const grip = button(page, "Reorder List A");
  const viewport = page.locator(".scroll-viewport").filter({ has: grip });
  const box = await viewport.boundingBox();
  const start = await midpoint(grip);
  await page.mouse.move(start.x, start.y);
  await page.mouse.down();
  await page.mouse.move(start.x, box.y + box.height - 5, { steps: 8 });
  await expect.poll(() => viewport.evaluate((element) => element.scrollTop)).toBeGreaterThan(150);
  await expect(label(page, "List ABC (0)")).toBeVisible();
  await page.mouse.up();
  await expect(label(page, "List BCA (1)")).toBeVisible();
});

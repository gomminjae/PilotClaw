import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

const path = "/?app=ios&width=390&height=440";
const text = (page, name) => page.getByText(name, { exact: true });

async function position(page, x, y) {
  const box = await page.locator("#preview").boundingBox();
  return { x: box.x + x * box.width / 390, y: box.y + y * box.height / 440 };
}

async function drag(page, x, y) {
  const from = await position(page, 91, 109);
  const to = await position(page, x, y);
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  await expect(text(page, "Dragging")).toBeVisible();
  await page.mouse.move(to.x, to.y, { steps: 10 });
  await page.mouse.up();
}

test("copies and moves UIKit drag items between views through their delegates", async ({ page }) => {
  await openPreview(page, text(page, "Ready"), path);
  await drag(page, 282, 112);
  await expect(text(page, "Copied Task 7")).toBeVisible();
  await expect(text(page, "Task")).toBeVisible();
  await drag(page, 282, 207);
  await expect(text(page, "Moved Task 7")).toBeVisible();
  await expect(text(page, "Task")).toHaveCount(0);
});

test("a forbidden or cancelled drop never delivers data and allows a new drag", async ({ page }) => {
  await openPreview(page, text(page, "Ready"), path);
  await drag(page, 282, 308);
  await expect(text(page, "Cancelled")).toBeVisible();
  await expect(text(page, "No drops")).toBeVisible();
  const cdp = await page.context().newCDPSession(page);
  const from = await position(page, 91, 109);
  await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [from] });
  await expect(text(page, "Dragging")).toBeVisible();
  const to = await position(page, 280, 110);
  await cdp.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [to] });
  await cdp.send("Input.dispatchTouchEvent", { type: "touchCancel", touchPoints: [] });
  await expect(text(page, "Cancelled")).toBeVisible();
  await expect(text(page, "No drops")).toBeVisible();
  await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [from] });
  await expect(text(page, "Dragging")).toBeVisible();
  for (let step = 1; step <= 6; step++) {
    const x = from.x + (to.x - from.x) * step / 6;
    const y = from.y + (to.y - from.y) * step / 6;
    await cdp.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [{ x, y }] });
  }
  await expect(text(page, "Dragging")).toBeVisible();
  await cdp.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await expect(text(page, "Copied Task 7")).toBeVisible();
});

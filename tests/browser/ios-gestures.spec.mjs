import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

async function rowPoint(page, row, x = 160) {
  const bounds = await page.locator("#preview").boundingBox();
  return {
    x: bounds.x + x * bounds.width / 320,
    y: bounds.y + (44 + 48 * row + 24) * bounds.height / 420,
  };
}

test("tap count, location, and button precedence follow the attached SwiftUI gestures", async ({ page }) => {
  await openPreview(page, page.getByText("Taps 0", { exact: true }));
  const taps = await rowPoint(page, 0, 24);
  await page.mouse.click(taps.x, taps.y);
  await expect(page.getByText("Taps 1", { exact: true })).toBeVisible();
  await page.mouse.dblclick(taps.x, taps.y);
  await expect(page.getByText("Taps 11", { exact: true })).toBeVisible();

  const double = await rowPoint(page, 1);
  await page.mouse.click(double.x, double.y);
  await expect(page.getByText("Double taps 0", { exact: true })).toBeVisible();
  await page.mouse.click(double.x, double.y);
  await expect(page.getByText("Double taps 1", { exact: true })).toBeVisible();

  const spatial = await rowPoint(page, 3, 54);
  await page.mouse.click(spatial.x, spatial.y);
  await expect(page.getByText("Local tap X 34", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Priority 0" }).click();
  await expect(page.getByRole("button", { name: "Priority 1" })).toBeVisible();
  await expect(page.getByText("Buttons 0 · Pressing no")).toBeVisible();
  await page.getByRole("button", { name: "Simultaneous 0" }).click();
  await expect(page.getByRole("button", { name: "Simultaneous 1" })).toBeVisible();
  await expect(page.getByText("Buttons 1 · Pressing no")).toBeVisible();
  await page.getByRole("button", { name: "Simultaneous 1" }).press("Enter");
  await expect(page.getByText("Buttons 2 · Pressing no")).toBeVisible();
});

test("a long press publishes pressing state and cancels if movement exceeds its tolerance", async ({ page }) => {
  const press = page.getByText("Long presses 0", { exact: true });
  await openPreview(page, press);
  const location = await rowPoint(page, 2);
  await page.mouse.move(location.x, location.y);
  await page.mouse.down();
  await expect(page.getByText("Buttons 0 · Pressing yes")).toBeVisible();
  await expect(page.getByText("Long presses 1", { exact: true })).toBeVisible();
  await page.mouse.up();
  await expect(page.getByText("Buttons 0 · Pressing no")).toBeVisible();

  await page.mouse.move(location.x, location.y);
  await page.mouse.down();
  await expect(page.getByText("Buttons 0 · Pressing yes")).toBeVisible();
  await page.mouse.move(location.x + 24, location.y);
  await expect(page.getByText("Buttons 0 · Pressing no")).toBeVisible();
  await page.mouse.up();
  await expect(page.getByText("Long presses 1", { exact: true })).toBeVisible();
});

test("two touch points deliver simultaneous magnification and rotation", async ({ page }) => {
  const initial = page.getByText("Scale 100 · Rotation 0 · Ends 0/0", { exact: true });
  await openPreview(page, initial);
  const cdp = await page.context().newCDPSession(page);
  const { x, y } = await rowPoint(page, 6);
  const touches = (dx, dy) => [
    { id: 1, x: x - dx, y: y - dy },
    { id: 2, x: x + dx, y: y + dy },
  ];
  await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: touches(20, 0) });
  await cdp.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: touches(32, 12) });
  await expect(page.getByText("Scale 171 · Rotation 21 · Ends 0/0", { exact: true })).toBeVisible();
  await expect(page.getByText("Pinching", { exact: true })).toBeVisible();
  await cdp.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await expect(page.getByText("Scale 171 · Rotation 21 · Ends 1/1", { exact: true })).toBeVisible();
  await expect(page.getByText("Pinching", { exact: true })).toHaveCount(0);
});

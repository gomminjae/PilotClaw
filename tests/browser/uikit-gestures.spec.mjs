import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

async function point(page, row, x = 160) {
  const box = await page.locator("#preview").boundingBox();
  return { x: box.x + x * box.width / 320, y: box.y + (79 + row * 57) * box.height / 420 };
}

test("UIKit gesture actions get local position, press state, pan translation, and swipe direction", async ({ page }) => {
  await openPreview(page, page.getByText("Ready", { exact: true }));
  const tap = await point(page, 0, 70);
  await page.mouse.click(tap.x, tap.y);
  await expect(page.getByText("Tapped X 46", { exact: true })).toBeVisible();

  const hold = await point(page, 1);
  await page.mouse.move(hold.x, hold.y);
  await page.mouse.down();
  await expect(page.getByText("Holding", { exact: true })).toBeVisible();
  await page.mouse.up();
  await expect(page.getByText("Released", { exact: true })).toBeVisible();

  const pan = await point(page, 2);
  await page.mouse.move(pan.x, pan.y);
  await page.mouse.down();
  await page.mouse.move(pan.x + 84, pan.y, { steps: 4 });
  await page.mouse.up();
  await expect(page.getByText("Pan 84", { exact: true })).toBeVisible();

  const swipe = await point(page, 3);
  await page.mouse.move(swipe.x, swipe.y);
  await page.mouse.down();
  await page.mouse.move(swipe.x + 64, swipe.y);
  await page.mouse.up();
  await expect(page.getByText("Pan 84", { exact: true })).toBeVisible();
  await page.mouse.move(swipe.x, swipe.y);
  await page.mouse.down();
  await page.mouse.move(swipe.x - 64, swipe.y);
  await page.mouse.up();
  await expect(page.getByText("Swiped left", { exact: true })).toBeVisible();
});

test("UIKit sends cancellation and delivers pinch and rotation state", async ({ page }) => {
  await openPreview(page, page.getByText("Ready", { exact: true }));
  const cdp = await page.context().newCDPSession(page);
  const pan = await point(page, 2);
  await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [pan] });
  await cdp.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [{ x: pan.x + 40, y: pan.y }] });
  // Let the browser dispatch the changed frame before delivering the cancellation.
  await page.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve))));
  await cdp.send("Input.dispatchTouchEvent", { type: "touchCancel", touchPoints: [] });
  await expect(page.getByText("Pan cancelled", { exact: true })).toBeVisible();

  for (const [row, label] of [[4, "Pinch 171"], [5, "Rotation 21"]]) {
    const target = await point(page, row);
    const touches = (dx, dy) => [
      { id: 1, x: target.x - dx, y: target.y - dy },
      { id: 2, x: target.x + dx, y: target.y + dy },
    ];
    await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: touches(20, 0) });
    await cdp.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: touches(32, 12) });
    await cdp.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    await expect(page.getByText(label, { exact: true })).toBeVisible();
  }
});

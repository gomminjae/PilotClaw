import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("animates a suspended SwiftUI update, moves its clip and hit region, and reverses from the current frame", async ({ page }) => {
  await page.clock.install();
  const marker = page.getByRole("button", { name: "Marker", exact: true });
  await openPreview(page, marker);
  await page.clock.pauseAt(await page.evaluate(() => Date.now() + 200));

  const origin = await marker.boundingBox();
  const canvas = await page.locator("#preview").boundingBox();
  const scale = canvas.width / 320;
  await page.getByRole("button", { name: "Animate", exact: true }).evaluate((button) => button.click());
  await page.clock.runFor(96);
  await expect(page.getByText("Target: right")).toBeVisible();
  const starting = await marker.boundingBox();
  expect((starting.x - origin.x) / scale).toBeLessThan(10);

  await page.clock.fastForward(440);
  const middle = await marker.boundingBox();
  expect((middle.x - origin.x) / scale).toBeGreaterThan(42);
  expect((middle.x - origin.x) / scale).toBeLessThan(88);
  const sample = (x, y) => [
    (x - canvas.x) * 320 / canvas.width,
    (y - canvas.y) * 420 / canvas.height,
  ];
  const oldCenter = sample(origin.x + origin.width / 2, origin.y + origin.height / 4);
  const center = sample(middle.x + middle.width / 2, middle.y + middle.height / 4);
  const pixels = () => canvasPixels(page, [oldCenter, center]);
  await expect.poll(async () => {
    const [old, current] = await pixels();
    return { oldIsBlue: old[2] === 255, current };
  }).toEqual({ oldIsBlue: false, current: [0, 0, 255] });

  await page.mouse.click(origin.x + origin.width / 2, origin.y + origin.height / 2);
  await expect(page.getByText("Hits: 0")).toBeVisible();
  await page.mouse.click(middle.x + middle.width / 2, middle.y + middle.height / 2);
  await expect(page.getByText("Hits: 1")).toBeVisible();
  expect((await marker.boundingBox()).x).toBe(middle.x);

  await page.getByRole("button", { name: "Reverse", exact: true }).evaluate((button) => button.click());
  await expect(page.getByText("Target: left")).toBeVisible();
  expect((await marker.boundingBox()).x).toBe(middle.x);
  await page.clock.fastForward(500);
  const returning = await marker.boundingBox();
  expect((returning.x - origin.x) / (middle.x - origin.x)).toBeCloseTo(0.5, 1);
  await page.clock.fastForward(550);
  expect((await marker.boundingBox()).x).toBe(origin.x);
});

test("keeps SwiftUI state and hit coordinates when display density changes", async ({ page }) => {
  const marker = page.getByRole("button", { name: "Marker", exact: true });
  await openPreview(page, marker, "/?app=ios&width=321&height=421");
  await marker.click();
  await expect(page.getByText("Hits: 1")).toBeVisible();

  const canvas = page.locator("#preview");
  const bounds = await canvas.boundingBox();
  const control = await marker.boundingBox();
  const clientX = control.x + control.width / 2;
  const clientY = control.y + control.height / 4;
  const viewport = page.viewportSize();
  const cdp = await page.context().newCDPSession(page);

  for (const [scale, heightChange, pixelWidth, pixelHeight] of [[1.5, 1, 482, 632], [2, 2, 642, 842]]) {
    await cdp.send("Emulation.setDeviceMetricsOverride", {
      width: viewport.width,
      // Chrome delivers the resolution media query event on a viewport change.
      height: viewport.height + heightChange,
      deviceScaleFactor: scale,
      mobile: false,
    });
    await expect(canvas).toHaveAttribute("width", String(pixelWidth));
    await expect(canvas).toHaveAttribute("height", String(pixelHeight));
    expect(await canvas.boundingBox()).toEqual(bounds);
    expect(await marker.boundingBox()).toEqual(control);
    await expect.poll(() => canvasPixels(page, [[clientX - bounds.x, clientY - bounds.y]], cdp))
      .toEqual([[0, 0, 255]]);
    await expect(page.getByText("Hits: 1")).toBeVisible();
  }

  await canvas.dispatchEvent("click", { clientX, clientY });
  await expect(page.getByText("Hits: 2")).toBeVisible();
});

import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

const white = [255, 255, 255];
const blue = [0, 0, 255];
const red = [255, 0, 0];
const halfBlue = [127, 127, 255];
const quarterBlue = [191, 191, 255];
const halfRed = [255, 127, 127];

const button = (page, name) => page.getByRole("button", { name, exact: true });
const state = (page, text) => page.getByText(`Alpha: ${text}`, { exact: true });

function near(actual, expected, tolerance = 2) {
  for (const [i, channel] of actual.entries()) {
    expect(Math.abs(channel - expected[i]), `pixel ${actual}, expected ${expected}`).toBeLessThanOrEqual(tolerance);
  }
}

async function start(page) {
  await page.clock.install();
  await openPreview(page, button(page, "Fade"));
  await page.clock.pauseAt(await page.evaluate(() => Date.now() + 100));
}

async function press(page, name, expected) {
  await button(page, name).evaluate((element) => element.click());
  await expect(state(page, expected)).toBeVisible();
}

test("composites clipped, nested and overlapping subtrees through the static endpoints", async ({ page }) => {
  await start(page);
  const pixels = await canvasPixels(page, [[40, 24], [100, 24], [160, 24], [205, 24], [250, 24], [305, 24],
    [158, 120], [162, 120], [238, 120], [242, 120]]);
  const expected = [white, blue, quarterBlue, halfRed, halfBlue, halfBlue,
    halfBlue, [127, 0, 127], [127, 0, 127], white];
  pixels.forEach((pixel, i) => near(pixel, expected[i]));
});

test("uses modifier order and transaction scopes, retaining and retargeting a running fade", async ({ page }) => {
  await start(page);
  const read = () => canvasPixels(page, [[64, 72], [128, 72], [192, 72], [256, 72]]);
  expect(await read()).toEqual([blue, blue, red, blue]);
  await press(page, "Fade", "0.0, summary, shown");
  await page.clock.fastForward(400);
  const [inFlight, outside, paint, suppressed] = await read();
  near(inFlight, [102, 102, 255], 15);
  expect(outside).toEqual(white);
  expect(suppressed).toEqual(white);
  // The inner animation interpolates the fill, while the outer opacity has snapped to 0.5.
  expect(paint[0]).toBeGreaterThan(180);
  expect(paint[0]).toBeLessThan(240);
  expect(paint[1]).toBeGreaterThan(155);
  expect(paint[2]).toBeGreaterThan(185);

  await press(page, "Detail", "0.0, detail, shown");
  near((await read())[0], inFlight);
  await press(page, "Retarget", "0.25, detail, shown");
  near((await read())[0], inFlight);
  await page.clock.fastForward(200);
  const [retargeted] = await read();
  near(retargeted, [147, 147, 255], 12);
  await page.clock.fastForward(250);
  near((await read())[0], quarterBlue);

  await press(page, "Reset", "1.0, detail, shown");
  await page.clock.fastForward(500);
  const [scoped, global, , nilScope] = await read();
  near(scoped, [96, 96, 255], 12);
  near(global, [96, 96, 255], 12);
  expect(nilScope).toEqual(blue);
  await page.clock.fastForward(550);
  expect(await read()).toEqual([blue, blue, red, blue]);
  await press(page, "Fade", "0.0, detail, shown");
  await page.clock.fastForward(1050);
  const zero = await read();
  expect([zero[0], zero[1], zero[3]]).toEqual([white, white, white]);
  near(zero[2], halfBlue);
});

test("composites a departing transition with live siblings and retains its own opacity and clip", async ({ page }) => {
  await start(page);
  const read = () => canvasPixels(page, [[120, 120], [200, 120], [242, 120]]);
  await press(page, "Toggle", "1.0, summary, hidden");
  await page.clock.fastForward(500);
  const removal = await read();
  near(removal[0], [191, 127, 191], 12);
  near(removal[1], [191, 0, 64], 12);
  expect(removal[2]).toEqual(white);
  await page.clock.fastForward(550);
  const [left, right] = await read();
  near(left, halfRed);
  expect(right).toEqual(red);

  await press(page, "Toggle", "1.0, summary, shown");
  await page.clock.fastForward(500);
  const insertion = await read();
  near(insertion[0], removal[0], 12);
  near(insertion[1], removal[1], 12);
  expect(insertion[2]).toEqual(white);
});

test("retains accessible controls while allowing taps through zero and keeping a faded scroll view clipped", async ({ page }) => {
  await start(page);
  await expect(button(page, "Transparent")).toBeVisible();
  const invisible = await button(page, "Transparent").boundingBox();
  await page.mouse.click(invisible.x + invisible.width / 2, invisible.y + invisible.height / 2);
  await expect(page.getByText("Hit: Underlying", { exact: true })).toBeVisible();
  const canvas = await page.locator("#preview").boundingBox();
  await page.mouse.click(canvas.x + 160, canvas.y + 288);
  await expect(page.getByText("Hit: Upper gesture", { exact: true })).toBeVisible();
  const read = () => canvasPixels(page, [[110, 344], [210, 314], [210, 344], [210, 372]]);
  const before = await read();
  expect(before[0]).toEqual(white);
  expect(before[1]).toEqual(white);
  near(before[2], halfRed);
  expect(before[3]).toEqual(white);

  const viewports = page.locator(".scroll-viewport");
  await page.mouse.move(canvas.x + 110, canvas.y + 344);
  await page.mouse.wheel(0, 100);
  expect(await viewports.first().evaluate((element) => element.scrollTop)).toBe(0);
  await page.mouse.move(canvas.x + 210, canvas.y + 344);
  await page.mouse.wheel(0, 100);
  await expect.poll(() => viewports.last().evaluate((element) => element.scrollTop)).toBe(48);
  await expect.poll(async () => (await read())[2][2]).toBe(255);
  near((await read())[2], halfBlue);
});

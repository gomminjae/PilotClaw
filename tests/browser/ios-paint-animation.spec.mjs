import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

const colors = {
  red: [255, 0, 0],
  blue: [0, 0, 255],
  green: [0, 255, 0],
  black: [0, 0, 0],
  white: [255, 255, 255],
};
const points = {
  dots: [[92, 176], [160, 176], [228, 176]],
  swatch: [92, 254],
  onBlack: [160, 254],
  onWhite: [228, 254],
  outside: [160, 355],
};

const button = (page, name) => page.getByRole("button", { name, exact: true });
async function start(page) {
  await page.clock.install();
  await openPreview(page, button(page, "Red"));
  await page.clock.pauseAt(await page.evaluate(() => Date.now() + 100));
}

async function choose(page, color) {
  await button(page, color).evaluate((element) => element.click());
  await expect(page.getByText(`Selected: ${color}`, { exact: true })).toBeVisible();
}

function expectColor(actual, expected, tolerance) {
  actual.forEach((channel, index) => {
    expect(Math.abs(channel - expected[index]), `channel ${index} of ${actual}`).toBeLessThanOrEqual(tolerance);
  });
}

test("animates retained circle fills through the native midpoint and composites alpha", async ({ page }) => {
  await start(page);
  const read = () => canvasPixels(page, [
    ...points.dots, points.swatch, points.onBlack, points.onWhite, points.outside,
  ]);
  const { red, blue, black, white } = colors;
  await expect.poll(read).toEqual([red, blue, blue, red, black, white, red]);

  await choose(page, "Blue");
  await expect.poll(async () => (await read()).at(-1)).toEqual(blue);
  await page.clock.fastForward(150);
  const [first, second, unchanged, swatch, onBlack, onWhite, outside] = await read();
  // The native probe measured about (138, 82, 160) at halfway after video encoding.
  expectColor(first, [140, 83, 162], 16);
  expectColor(second, [140, 83, 162], 16);
  expectColor(swatch, [140, 83, 162], 16);
  expect(unchanged).toEqual(blue);
  expect(outside).toEqual(blue);
  expectColor(onBlack, [0, 0, 128], 15);
  expectColor(onWhite, [127, 127, 255], 15);

  await page.clock.fastForward(175);
  await expect.poll(read).toEqual([blue, red, blue, blue, blue, blue, blue]);
});

test("retargets from the drawn color and retains a running fill across an unrelated update", async ({ page }) => {
  await start(page);
  const read = () => canvasPixels(page, [points.swatch, points.onBlack, points.onWhite, points.outside]);
  await choose(page, "Blue");
  await page.clock.fastForward(120);
  const [before] = await read();
  expect(before[0]).toBeGreaterThan(145);
  expect(before[2]).toBeGreaterThan(80);
  expect(before[1]).toBeGreaterThan(60);

  await button(page, "Show detail").evaluate((element) => element.click());
  await expect(page.getByText("Detail", { exact: true })).toBeVisible();
  expectColor((await read())[0], before, 2);

  await choose(page, "Green");
  const [retargeted, , , outside] = await read();
  expectColor(retargeted, before, 2);
  expect(outside).toEqual(colors.green);
  await page.clock.fastForward(150);
  const [moving] = await read();
  expect(moving[1]).toBeGreaterThan(before[1] + 45);
  expect(moving[1]).toBeLessThan(220);
  expect(moving[2]).toBeGreaterThan(30);
  expect(moving[2]).toBeLessThan(before[2]);

  await page.clock.fastForward(175);
  const [end, onBlack, onWhite] = await read();
  expect(end).toEqual(colors.green);
  expectColor(onBlack, [0, 128, 0], 2);
  expectColor(onWhite, [127, 255, 127], 2);
  await choose(page, "Red");
  await page.clock.fastForward(325);
  await expect.poll(read).toEqual([colors.red, colors.black, colors.white, colors.red]);
});

test("updates fill immediately when the app supplies nil for Reduce Motion", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  await start(page);
  await expect(page.getByText("Reduced motion", { exact: true })).toBeVisible();
  const read = () => canvasPixels(page, [points.swatch, points.onBlack, points.onWhite]);
  await choose(page, "Blue");
  await expect.poll(read).toEqual([colors.blue, colors.blue, colors.blue]);
  await page.clock.fastForward(150);
  expect(await read()).toEqual([colors.blue, colors.blue, colors.blue]);
  await choose(page, "Red");
  await expect.poll(read).toEqual([colors.red, colors.black, colors.white]);
});

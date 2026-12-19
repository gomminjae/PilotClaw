import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("plays a bundled framework GIF and stops after the requested repeats", async ({ page }) => {
  const resource = page.waitForResponse((response) => response.url().endsWith(
    "/App.app/PreviewFrames.framework/Sequence.gif",
  ));
  const timing = page.getByText("–/– 10/100 20/20 30/30 40/40 90/90 1300/1300", { exact: true });
  await openPreview(page, timing, "/?app=ios&width=390&height=420");
  expect((await resource).ok()).toBe(true);

  const cdp = await page.context().newCDPSession(page);
  const pixels = () => canvasPixels(page, [[171, 62], [219, 62]], cdp);
  const red = ([r, g, b]) => r > 200 && g < 70 && b < 70;
  const blue = ([r, g, b]) => r < 70 && g < 115 && b > 190;
  const observe = (matches, timeout = 4_000) => expect.poll(async () => matches(...await pixels()), {
    timeout, intervals: [40],
  }).toBe(true);
  const first = () => observe((left, right) => red(left) && red(right));
  const second = () => observe((left, right) => red(left) && blue(right));
  const readPlayback = () => page.getByRole("button", { name: "Check playback" }).click();

  // Two successive images appear before any input, and the sequence loops.
  await first();
  await second();
  await first();
  await second();
  await readPlayback();
  await expect(page.getByText("Animating", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Stop", exact: true }).click();
  await readPlayback();
  await expect(page.getByText("Stopped", { exact: true })).toBeVisible();
  const stopped = await pixels();
  expect(stopped.every((pixel) => !red(pixel) && !blue(pixel))).toBe(true);
  await page.waitForTimeout(400);
  expect(await pixels()).toEqual(stopped);

  await page.getByRole("button", { name: "Play twice", exact: true }).click();
  await second();
  await first();
  await second();
  await observe((left, right) => [left, right].every((pixel, index) =>
    pixel.every((component, channel) => component === stopped[index][channel])), 2_200);
  await readPlayback();
  await expect(page.getByText("Stopped", { exact: true })).toBeVisible();
});

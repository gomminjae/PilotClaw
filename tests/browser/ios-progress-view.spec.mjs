import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

async function trackAnimationFrames(page) {
  await page.addInitScript(() => {
    const requestFrame = window.requestAnimationFrame;
    window.previewFrameCount = 0;
    window.requestAnimationFrame = (callback) => requestFrame.call(window, (time) => {
      window.previewFrameCount += 1;
      callback(time);
    });
  });
  return () => page.evaluate(() => window.previewFrameCount);
}

test("draws native-sized progress views with stable layout and exposes progress as state changes", async ({ page }) => {
  const frameCount = await trackAnimationFrames(page);
  await page.emulateMedia({ reducedMotion: "no-preference" });
  const spinner = page.getByRole("progressbar", { name: "Loading", exact: true });
  const titled = page.getByRole("progressbar", { name: "Loading options…" });
  const small = page.getByRole("progressbar", { name: "Preparing" });
  const download = page.getByRole("progressbar", { name: "Downloading" });
  const advance = page.getByRole("button", { name: "Advance" });
  await openPreview(page, spinner, "/");

  const canvas = await page.locator("#preview").boundingBox();
  const scale = canvas.width / 320;
  const spinnerBounds = await spinner.boundingBox();
  expect(spinnerBounds.width / scale).toBeCloseTo(20, 0);
  expect(spinnerBounds.height / scale).toBeCloseTo(20, 0);
  expect((await small.boundingBox()).height / scale).toBeCloseTo(14, 0);
  const titledBounds = await titled.boundingBox();
  expect(titledBounds.height / scale).toBeGreaterThan(42);
  expect(titledBounds.height / scale).toBeLessThan(51);
  expect((await download.boundingBox()).width / scale).toBeCloseTo(180, 0);
  for (const indicator of [spinner, titled, small]) {
    await expect(indicator).not.toHaveAttribute("aria-valuenow", /.+/);
  }
  await expect(download).toHaveAttribute("aria-valuenow", "40");
  await expect(page.getByRole("progressbar", { name: "Installing" })).toHaveAttribute("aria-valuenow", "50");
  await expect(page.getByRole("progressbar", { name: "Finishing" })).toHaveAttribute("aria-valuenow", "75");
  const initialAX = await titled.ariaSnapshot();
  expect(initialAX.trim()).toBe('- progressbar "Loading options…"');

  const x = (titledBounds.x - canvas.x + titledBounds.width / 2) / scale;
  const y = (titledBounds.y - canvas.y) / scale;
  const spinnerPixels = () => canvasPixels(page, [[x, y + 3], [x + 7, y + 10], [x, y + 17], [x - 7, y + 10]]);
  const before = await spinnerPixels();
  expect(before.some(([red, green, blue]) => red > green && red > blue)).toBe(true);
  await expect.poll(spinnerPixels).not.toEqual(before);
  expect(await titled.boundingBox()).toEqual(titledBounds);
  expect(await spinner.boundingBox()).toEqual(spinnerBounds);

  const downloadBounds = await download.boundingBox();
  const fillX = (downloadBounds.x - canvas.x) / scale + 110;
  const fillY = (downloadBounds.y - canvas.y + downloadBounds.height) / scale - 2;
  const fillPixel = () => canvasPixels(page, [[fillX, fillY]]);
  expect(await fillPixel()).not.toEqual([[255, 0, 0]]);
  await advance.click();
  await expect(download).toHaveAttribute("aria-valuenow", "80");
  await expect.poll(fillPixel).toEqual([[255, 0, 0]]);
  expect(await download.boundingBox()).toEqual(downloadBounds);
  await page.getByRole("button", { name: "Clear value" }).click();
  await expect(download).not.toHaveAttribute("aria-valuenow", /.+/);
  await expect.poll(fillPixel).not.toEqual([[255, 0, 0]]);

  await page.getByRole("button", { name: "Toggle loading" }).click();
  await expect(spinner).toHaveCount(0);
  await expect(titled).toHaveCount(0);
  const framesAfterUnmount = await frameCount();
  await page.waitForTimeout(250);
  expect(await frameCount()).toBe(framesAfterUnmount);
});

test("keeps the circular loading indicator moving under Reduce Motion like iOS", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  const spinner = page.getByRole("progressbar", { name: "Loading", exact: true });
  await openPreview(page, spinner, "/");
  const bounds = await spinner.boundingBox();
  const pixels = await page.screenshot({ clip: bounds });
  await expect.poll(() => page.screenshot({ clip: bounds })).not.toEqual(pixels);
  await page.emulateMedia({ reducedMotion: "no-preference" });
  expect(await spinner.boundingBox()).toEqual(bounds);
});

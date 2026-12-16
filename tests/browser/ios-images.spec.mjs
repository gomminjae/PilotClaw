import { expect, test } from "@playwright/test";

test("SwiftUI renders PNG alpha and updates the image to JPEG", async ({ page }, info) => {
  await page.goto(info.project.name === "ios-images-export" ? "/" : "/?app=ios");
  const button = page.getByRole("button", { name: "Switch image" });
  await expect(button).toBeVisible({ timeout: 25_000 });
  await expect.poll(async () => {
    const [background, transparent, solid] = await renderedPixels(page);
    return [
      [41, 61, 133].every((channel, i) => Math.abs(channel - background[i]) < 3),
      transparent.every((channel, i) => Math.abs(channel - background[i]) < 3),
      solid[0] > 220 && solid[1] < 45 && solid[2] < 45,
    ];
  }).toEqual([true, true, true]);

  await button.click({ position: { x: 2, y: 2 } });
  await expect.poll(async () => {
    const [, left, right] = await renderedPixels(page);
    return [left, right].every(([r, g, b]) => r < 55 && g > 170 && b < 75);
  }).toBe(true);
});

async function renderedPixels(page) {
  const capture = await page.locator("#preview").screenshot();
  return page.evaluate(async (base64) => {
    const bytes = Uint8Array.from(atob(base64), (value) => value.charCodeAt(0));
    const image = await createImageBitmap(new Blob([bytes], { type: "image/png" }));
    const canvas = new OffscreenCanvas(image.width, image.height);
    const context = canvas.getContext("2d");
    context.drawImage(image, 0, 0);
    return [116, 140, 180].map((x) => Array.from(context.getImageData(
      Math.floor(x * image.width / 320), Math.floor(184 * image.height / 420), 1, 1,
    ).data));
  }, capture.toString("base64"));
}

import { expect, test } from "@playwright/test";

export async function openPreview(page, firstControl, path = "/?app=ios") {
  await test.step("Load the WebGPU preview", async () => {
    const response = await page.goto(path);
    expect(response?.ok(), "Preview page returned a successful response").toBe(true);

    // The controls appear only after the WebGPU engine draws the first frame.
    const failure = page.getByText(/^Preview failed:/);
    await expect(firstControl.or(failure).first()).toBeVisible({ timeout: 25_000 });
    expect(await failure.allTextContents(), "Preview startup errors").toEqual([]);
  });
}

export async function canvasPixels(page, points, cdp) {
  const canvas = page.locator("#preview");
  const [width, height] = await canvas.evaluate(({ dataset }) => [
    Number(dataset.logicalWidth), Number(dataset.logicalHeight),
  ]);
  // Playwright's locator screenshot restores the context's original display metrics.
  const base64 = cdp
    ? (await cdp.send("Page.captureScreenshot", {
      format: "png", clip: { ...await canvas.boundingBox(), scale: 1 },
    })).data
    : (await canvas.screenshot()).toString("base64");
  return page.evaluate(async ({ base64, points, width, height }) => {
    const bytes = Uint8Array.from(atob(base64), (value) => value.charCodeAt(0));
    const image = await createImageBitmap(new Blob([bytes], { type: "image/png" }));
    const bitmap = new OffscreenCanvas(image.width, image.height);
    const context = bitmap.getContext("2d");
    context.drawImage(image, 0, 0);
    return points.map(([x, y]) => Array.from(context.getImageData(
      Math.floor(x * image.width / width), Math.floor(y * image.height / height), 1, 1,
    ).data.slice(0, 3)));
  }, { base64, points, width, height });
}

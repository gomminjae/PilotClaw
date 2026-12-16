import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("SwiftUI sizes a UIKit view, routes its actions and dismantles it on removal", async ({ page }) => {
  const nativeButton = page.getByRole("button", { name: /^UIKit / });
  await openPreview(page, nativeButton);
  const readLifecycle = page.getByRole("button", { name: "Read lifecycle", exact: true });
  await readLifecycle.click();
  await expect(page.getByText("Mounted 1, dismantled 0")).toBeVisible();
  expect(await nativeButton.boundingBox()).toMatchObject({ width: 124, height: 52 });
  await nativeButton.click({ position: { x: 2, y: 2 } });
  await expect(page.getByText("Count 1", { exact: true })).toBeVisible();
  await expect(nativeButton).toHaveText("UIKit 1");

  await page.getByRole("button", { name: "Widen", exact: true }).click();
  await expect.poll(async () => (await nativeButton.boundingBox())?.width).toBe(224);
  await page.getByRole("button", { name: "Disable", exact: true }).click();
  await expect(nativeButton).toBeDisabled();
  await page.getByRole("button", { name: "Enable", exact: true }).click();
  await expect(nativeButton).toBeEnabled();
  await readLifecycle.click();
  await expect(page.getByText("Mounted 1, dismantled 0")).toBeVisible();

  await page.getByRole("button", { name: "Remove", exact: true }).click();
  await expect(nativeButton).toHaveCount(0);
  await readLifecycle.click();
  await expect(page.getByText("Mounted 1, dismantled 1")).toBeVisible();
  await page.getByRole("button", { name: "Reinsert", exact: true }).click();
  await expect(nativeButton).toHaveText("UIKit 1");
  await readLifecycle.click();
  await expect(page.getByText("Mounted 2, dismantled 1")).toBeVisible();
});

test("UIKit layer borders and clipping are visible inside SwiftUI", async ({ page }) => {
  const nativeButton = page.getByRole("button", { name: /^UIKit / });
  await openPreview(page, nativeButton);
  const colors = async () => {
    const canvas = page.locator("#preview");
    const [width, height] = await canvas.evaluate(({ dataset }) => [
      Number(dataset.logicalWidth), Number(dataset.logicalHeight),
    ]);
    const surface = await canvas.boundingBox();
    const button = await nativeButton.boundingBox();
    const left = (button.x - surface.x) * width / surface.width - 8;
    const top = (button.y - surface.y) * height / surface.height - 6;
    const offsets = [[1, 1], [69, 1], [69, 4], [9, 7], [12, 28]];
    return canvasPixels(page, offsets.map(([x, y]) => [left + x, top + y]));
  };

  const white = [255, 255, 255];
  const magenta = [255, 0, 255];
  const black = [0, 0, 0];
  const cyan = [0, 255, 255];
  await expect.poll(colors).toEqual([white, magenta, black, cyan, cyan]);
  await page.getByRole("button", { name: "Clip corners", exact: true }).click();
  await expect.poll(colors).toEqual([white, magenta, black, white, cyan]);
});

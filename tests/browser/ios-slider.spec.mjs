import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("UIViewRepresentable paints custom geometry and images and commits a touch drag once", async ({ page }) => {
  const slider = page.getByRole("slider", { name: "Font size" });
  await openPreview(page, slider);
  await expect(slider).toHaveValue("3");
  const canvas = await page.locator("#preview").boundingBox();
  const box = await slider.boundingBox();
  const local = (x, y) => [box.x - canvas.x + x, box.y - canvas.y + y];
  const rgb = { fill: [0, 153, 51], rest: [0, 51, 204], normal: [255, 130, 30], pressed: [240, 50, 160] };
  await expect.poll(() => canvasPixels(page, [local(40, 34), local(166, 34), local(75, 34)]))
    .toEqual([rgb.fill, rgb.rest, rgb.normal]);
  expect((await canvasPixels(page, [local(166, 22)]))[0]).not.toEqual(rgb.rest);

  const cdp = await page.context().newCDPSession(page);
  const touch = (type, x) => cdp.send("Input.dispatchTouchEvent", {
    type, touchPoints: x === undefined ? [] : [{ x: box.x + x, y: box.y + 34 }],
  });
  await touch("touchStart", 75);
  await expect.poll(() => canvasPixels(page, [local(75, 34)])).toEqual([rgb.pressed]);
  await touch("touchMove", 186);
  await expect(slider).toHaveValue("6");
  await expect(page.getByText("Font size 300 after 0 actions")).toBeVisible();
  await expect.poll(() => canvasPixels(page, [local(186, 34)])).toEqual([rgb.pressed]);
  await touch("touchEnd");
  await expect(page.getByText("Font size 600 after 1 actions")).toBeVisible();
  await expect.poll(() => canvasPixels(page, [local(186, 34)])).toEqual([rgb.normal]);

  await slider.press("Home");
  await expect(page.getByText("Font size 200 after 2 actions")).toBeVisible();
  await touch("touchStart", 38);
  await expect.poll(() => canvasPixels(page, [local(38, 34)])).toEqual([rgb.pressed]);
  await touch("touchCancel");
  await expect.poll(() => canvasPixels(page, [local(38, 34)])).toEqual([rgb.normal]);
  await expect(page.getByText("Font size 200 after 2 actions")).toBeVisible();

  await page.getByRole("button", { name: "Widen" }).click();
  await expect.poll(async () => (await slider.boundingBox()).width - box.width).toBeCloseTo(40, 0);
  const wide = await slider.boundingBox();
  await page.mouse.click(wide.x + 226, wide.y + 34);
  await expect(page.getByText("Font size 600 after 3 actions")).toBeVisible();
  await page.mouse.click(wide.x + 226, wide.y + 34);
  await expect(page.getByText("Font size 600 after 4 actions")).toBeVisible();
});

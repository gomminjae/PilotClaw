import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("UIKit slider exposes its range and sends continuous pointer and keyboard actions", async ({ page }) => {
  const slider = page.getByRole("slider", { name: "Level", exact: true });
  const disabled = page.getByRole("slider", { name: "Disabled level" });
  await openPreview(page, slider);
  await expect(slider).toHaveValue("25");
  await expect(disabled).toBeDisabled();

  const cdp = await page.context().newCDPSession(page);
  const { root } = await cdp.send("DOM.getDocument");
  const { nodeId } = await cdp.send("DOM.querySelector", {
    nodeId: root.nodeId, selector: 'input[aria-label="Level"]',
  });
  const { nodes: [accessible] } = await cdp.send("Accessibility.getPartialAXTree", { nodeId });
  expect(accessible.role.value).toBe("slider");
  expect(accessible.value.value).toBe(25);
  expect(accessible.properties).toEqual(expect.arrayContaining([
    expect.objectContaining({ name: "valuemin", value: expect.objectContaining({ value: 0 }) }),
    expect.objectContaining({ name: "valuemax", value: expect.objectContaining({ value: 100 }) }),
  ]));

  const box = await slider.boundingBox();
  const y = box.y + box.height / 2;
  await page.mouse.move(box.x + 62, y);
  await page.mouse.down();
  await expect(slider).toHaveValue("25");
  await page.mouse.move(box.x + 112, y);
  await expect(page.getByText("Value 50 after 1 actions")).toBeVisible();
  await page.mouse.move(box.x + 300, y);
  await expect(page.getByText("Value 100 after 2 actions")).toBeVisible();
  await page.mouse.up();
  await expect(slider).toBeFocused();
  await expect(slider).toHaveValue("100");

  await page.keyboard.press("ArrowLeft");
  await expect(slider).toHaveValue("99");
  await page.keyboard.press("Home");
  await expect(slider).toHaveValue("0");
  await page.keyboard.press("ArrowUp");
  await expect(page.getByText("Value 1 after 5 actions")).toBeVisible();
  await page.keyboard.press("End");
  await expect(slider).toHaveValue("100");
  await page.keyboard.press("ArrowRight");
  await expect(page.getByText("Value 100 after 6 actions")).toBeVisible();

  const blocked = await disabled.boundingBox();
  await page.mouse.click(blocked.x + blocked.width - 25, blocked.y + blocked.height / 2);
  await expect(disabled).toHaveValue("0.5");
  await expect(disabled).not.toBeFocused();
  await expect(page.getByText("Value 100 after 6 actions")).toBeVisible();
});

test("setValue animates the painted thumb and keeps programmatic changes silent", async ({ page }) => {
  await page.clock.install();
  const slider = page.getByRole("slider", { name: "Level", exact: true });
  await openPreview(page, slider);
  await page.clock.pauseAt(await page.evaluate(() => Date.now() + 100));
  const button = page.getByRole("button", { name: "Set Level to 75" });
  const thumb = [255, 64, 128];
  const pixels = () => canvasPixels(page, [[94, 124], [144, 124], [195, 124]]);
  expect((await pixels())[0]).toEqual(thumb);

  await button.evaluate((input) => input.click());
  await expect(slider).toHaveValue("75");
  expect((await pixels())[0]).toEqual(thumb);
  await page.clock.runFor(128);
  await expect.poll(async () => (await pixels())[1]).toEqual(thumb);
  await page.clock.runFor(160);
  await expect.poll(async () => (await pixels())[2]).toEqual(thumb);
  await expect(page.getByText("Value 25 after 0 actions")).toBeVisible();
});

import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

const previewPath = "/?app=ios&width=390&height=320";

function listControls(page) {
  return {
    row: (name) => page.getByRole("button", { name, exact: true }),
    disclosure: (name = "Show row actions") => page.getByRole("button", { name, exact: true }),
    viewport: page.locator("#scroll-viewport"),
  };
}

async function drag(page, x, y, dx, dy) {
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x + dx, y + dy, { steps: 10 });
  await page.mouse.up();
}

async function swipe(page, viewport, row, distance) {
  const list = await viewport.boundingBox();
  const bounds = await row.boundingBox();
  const x = distance > 0 ? list.x + 24 : list.x + list.width - 24;
  await drag(page, x, bounds.y + bounds.height / 2, distance, 0);
}

test("swipes reveal enabled and disabled row actions and respect full-swipe policy", async ({ page }) => {
  const { row, viewport } = listControls(page);
  await openPreview(page, row("Row 1: 0"), previewPath);
  await row("Row 1: 0").click();

  await swipe(page, viewport, row("Row 1: 1"), -20);
  await expect(row("Delete 1")).toHaveCount(0);
  await swipe(page, viewport, row("Row 1: 1"), -250);
  await expect(row("Delete 1")).toBeVisible();
  await expect(row("Row 1: 1")).toBeVisible();
  const button = await row("Delete 1").boundingBox();
  const canvas = await page.locator("#preview").boundingBox();
  const pixel = [(button.x + 4 - canvas.x) * 390 / canvas.width, (button.y + 4 - canvas.y) * 320 / canvas.height];
  expect((await canvasPixels(page, [pixel]))[0]).toEqual([198, 40, 40]);

  await row("Add 1").click();
  await expect(row("Row 1: 2")).toBeVisible();
  await expect(row("Delete 1")).toHaveCount(0);

  await swipe(page, viewport, row("Row 2: 0"), 245);
  await expect(row("Star 2")).toBeDisabled();
  const disabled = await row("Star 2").boundingBox();
  await page.mouse.click(disabled.x + disabled.width / 2, disabled.y + disabled.height / 2);
  await expect(row("Row 2: 0")).toBeVisible();
  await expect(row("Row 2: 0 starred")).toHaveCount(0);
  await swipe(page, viewport, row("Row 1: 2"), 245);
  await expect(row("Row 1: 2 starred")).toBeVisible();
  await expect(row("Star 2")).toHaveCount(0);

  await swipe(page, viewport, row("Row 3: 0"), -245);
  await expect(row("Row 3: 0")).toHaveCount(0);
  await expect(row("Row 1: 2 starred")).toBeVisible();
});

test("keyboard reveals both edges and activates a row action", async ({ page }) => {
  const { row, disclosure } = listControls(page);
  await openPreview(page, row("Row 1: 0"), previewPath);

  await page.keyboard.press("Tab");
  await expect(row("Row 1: 0")).toBeFocused();
  await page.keyboard.press("Tab");
  await expect(disclosure().first()).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(disclosure("Hide row actions")).toBeFocused();
  await expect(row("Star 1")).toBeVisible();
  await expect(row("Delete 1")).toBeVisible();
  for (let i = 0; i < 3; i++) {
    await page.keyboard.press("Tab");
    if (await row("Star 1").evaluate((element) => element === document.activeElement)) break;
  }
  await expect(row("Star 1")).toBeFocused();
  await page.keyboard.press("Space");
  await expect(disclosure("Hide row actions")).toHaveCount(0);
  await expect(row("Row 1: 0 starred")).toBeVisible();
});

test("pull refresh runs once at the top and retains state through an async reorder", async ({ page }) => {
  const { row, viewport } = listControls(page);
  await openPreview(page, row("Row 1: 0"), previewPath);
  await row("Row 1: 0").click();
  const { x, y, width } = await viewport.boundingBox();
  const pull = (distance) => drag(page, x + width / 2, y + 22, 0, distance);
  const scrollTop = () => viewport.evaluate((element) => element.scrollTop);
  const refreshCount = (completed, started) => page.getByText(`Refreshes: ${completed} / ${started}`, { exact: true });

  await viewport.hover();
  await page.mouse.wheel(0, 800);
  await expect.poll(scrollTop).toBeGreaterThan(0);
  await pull(110);
  await expect(refreshCount(0, 0)).toBeVisible();
  await viewport.hover();
  await page.mouse.wheel(0, -2000);
  await expect.poll(scrollTop).toBe(0);

  await pull(30);
  await expect(refreshCount(0, 0)).toBeVisible();
  await expect(page.getByRole("progressbar")).toHaveCount(0);
  await pull(105);
  await expect(refreshCount(0, 1)).toBeVisible();
  await expect(page.getByRole("progressbar")).toBeVisible();
  await pull(105);
  await expect(refreshCount(1, 1)).toBeVisible();
  await expect(page.getByRole("progressbar")).toHaveCount(0);
  expect((await row("Row 2: 0").boundingBox()).y).toBeLessThan((await row("Row 1: 1").boundingBox()).y);
  await expect.poll(scrollTop).toBe(0);
});

test("touch still scrolls vertically and can refresh or swipe actions", async ({ page }) => {
  const { row, viewport } = listControls(page);
  await openPreview(page, row("Row 1: 0"), previewPath);
  const cdp = await page.context().newCDPSession(page);
  await cdp.send("Emulation.setTouchEmulationEnabled", { enabled: true });
  const touch = (type, x, y) => cdp.send("Input.dispatchTouchEvent", {
    type, touchPoints: x === undefined ? [] : [{ x, y }],
  });
  const slide = async (x, y, dx, dy, finish = "touchEnd") => {
    await touch("touchStart", x, y);
    for (let i = 1; i <= 10; i++) await touch("touchMove", x + dx * i / 10, y + dy * i / 10);
    await touch(finish);
  };
  const { x, y, width } = await viewport.boundingBox();
  const scrollTop = () => viewport.evaluate((element) => element.scrollTop);
  await slide(x + width / 2, y + 220, 0, -160);
  await expect.poll(scrollTop).toBeGreaterThan(40);
  await slide(x + width / 2, y + 40, 0, 220);
  await expect.poll(scrollTop).toBe(0);
  await expect(page.getByText("Refreshes: 0 / 0")).toBeVisible();

  await slide(x + width / 2, y + 25, 0, 105, "touchCancel");
  await expect(page.getByRole("progressbar")).toHaveCount(0);
  await expect(page.getByText("Refreshes: 0 / 0")).toBeVisible();

  const first = await row("Row 1: 0").boundingBox();
  await slide(x + width - 24, first.y + first.height / 2, -85, 0);
  await expect(row("Delete 1")).toBeVisible();
  await slide(x + width / 2, y + 25, 0, 105);
  await expect(page.getByText("Refreshes: 1 / 1")).toBeVisible();
  await expect(row("Delete 1")).toHaveCount(0);
});

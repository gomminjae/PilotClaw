import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

const previewPath = "/?app=ios&width=390&height=450";
const button = (page, name) => page.getByRole("button", { name, exact: true });
const item = (page, id) => button(page, `Item ${id}`);
const viewport = (page) => page.locator(".scroll-viewport[data-row-swipe]");

async function swipe(page, row, dx) {
  const list = await viewport(page).boundingBox();
  const { y, height } = await row.boundingBox();
  const x = dx > 0 ? list.x + 22 : list.x + list.width - 22;
  await page.mouse.move(x, y + height / 2);
  await page.mouse.down();
  await page.mouse.move(x + dx, y + height / 2, { steps: 10 });
  await page.mouse.up();
}

test("swipes use the correct row, edge, action order and full-swipe policy", async ({ page }) => {
  await openPreview(page, item(page, 1), previewPath);
  await item(page, 1).click();
  await expect(page.getByText("Selected 1 (1)")).toBeVisible();

  await swipe(page, item(page, 1), 22);
  await expect(button(page, "Flag 1")).toHaveCount(0);
  await swipe(page, item(page, 1), 75);
  await expect(button(page, "Flag 1")).toBeVisible();
  await expect(button(page, "Archive 1")).toHaveCount(0);
  await button(page, "Flag 1").click();
  await expect(page.getByText("Performed Flag 1 (1)")).toBeVisible();
  await expect(button(page, "Flag 1")).toHaveCount(0);

  await swipe(page, item(page, 1), -250);
  const archive = button(page, "Archive 1");
  const remove = button(page, "Delete 1");
  await expect(archive).toBeVisible();
  await expect(remove).toBeVisible();
  const bounds = await archive.boundingBox();
  expect(bounds.x).toBeGreaterThan((await remove.boundingBox()).x);
  const canvas = await page.locator("#preview").boundingBox();
  const pixel = [(bounds.x + 4 - canvas.x) * 390 / canvas.width, (bounds.y + 4 - canvas.y) * 450 / canvas.height];
  expect((await canvasPixels(page, [pixel]))[0]).toEqual([31, 82, 166]);
  await expect(page.getByText("Performed Flag 1 (1)")).toBeVisible();
  await archive.click();
  await expect(page.getByText("Performed Archive 1 (2)")).toBeVisible();
  await expect(page.getByText("Selected 1 (1)")).toBeVisible();
  await expect(item(page, 1)).toBeVisible();

  await swipe(page, item(page, 3), -80);
  await expect(button(page, "Hide row actions")).toHaveCount(0);
  await expect(page.getByText("Selected 1 (1)")).toBeVisible();
  await swipe(page, item(page, 2), -250);
  await expect(page.getByText("Performed Delete 2 (3)")).toBeVisible();
  await expect(item(page, 2)).toHaveCount(0);
  await expect(item(page, 3)).toBeVisible();
});

test("the table's effective direction mirrors its swipe edges and disclosure", async ({ page }) => {
  await openPreview(page, item(page, 1), previewPath);
  const list = await viewport(page).boundingBox();
  const midpoint = list.x + list.width / 2;
  await button(page, "Use right-to-left").click();
  await expect.poll(async () => (await button(page, "Show row actions").first().boundingBox()).x)
    .toBeLessThan(midpoint);

  await swipe(page, item(page, 1), -75);
  const flag = button(page, "Flag 1");
  await expect(flag).toBeVisible();
  expect((await flag.boundingBox()).x).toBeGreaterThan(midpoint);
  await expect(button(page, "Archive 1")).toHaveCount(0);
  await flag.click();
  await expect(page.getByText("Performed Flag 1 (1)")).toBeVisible();

  await swipe(page, item(page, 1), 250);
  const archive = button(page, "Archive 1");
  const remove = button(page, "Delete 1");
  await expect(archive).toBeVisible();
  await expect(remove).toBeVisible();
  expect((await archive.boundingBox()).x).toBeLessThan((await remove.boundingBox()).x);
  expect((await remove.boundingBox()).x).toBeLessThan(midpoint);
  expect((await button(page, "Hide row actions").boundingBox()).x).toBeGreaterThan((await remove.boundingBox()).x);
  await archive.click();
  await expect(page.getByText("Performed Archive 1 (2)")).toBeVisible();

  await swipe(page, item(page, 2), 250);
  await expect(page.getByText("Performed Delete 2 (3)")).toBeVisible();
  await expect(item(page, 2)).toHaveCount(0);
  await expect(page.getByText("Selected none (0)")).toBeVisible();

  await button(page, "Use left-to-right").click();
  await expect.poll(async () => (await button(page, "Show row actions").first().boundingBox()).x)
    .toBeGreaterThan(midpoint);
  await swipe(page, item(page, 1), 75);
  await expect(flag).toBeVisible();
  expect((await flag.boundingBox()).x).toBeLessThan(midpoint);
});

test("the row disclosure and revealed actions work with Tab, Enter and Space", async ({ page }) => {
  await openPreview(page, item(page, 1), previewPath);
  await page.keyboard.press("Tab");
  await expect(item(page, 1)).toBeFocused();
  await page.keyboard.press("Tab");
  await expect(button(page, "Show row actions").first()).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(button(page, "Hide row actions")).toBeFocused();
  await expect(button(page, "Flag 1")).toBeVisible();
  await expect(button(page, "Delete 1")).toBeVisible();
  await page.keyboard.press("Tab");
  await expect(button(page, "Flag 1")).toBeFocused();
  await page.keyboard.press("Space");
  await expect(page.getByText("Performed Flag 1 (1)")).toBeVisible();
  await expect(button(page, "Hide row actions")).toHaveCount(0);
  await expect(page.getByText("Selected none (0)")).toBeVisible();
});

test("asynchronous completion disables the pending actions and cannot close a replacement row", async ({ page }) => {
  await openPreview(page, item(page, 1), previewPath);
  const retry = button(page, "Retry 4");
  const keep = button(page, "Keep 4");
  const cancelled = (count) => page.getByText(`Cancelled Retry 4 (${count})`);
  const waiting = (count) => page.getByText(`Waiting for Retry 4 (${count})`);
  const start = async (count) => {
    await swipe(page, item(page, 4), -85);
    await retry.click();
    await expect(waiting(count)).toBeVisible();
    await expect(retry).toBeDisabled();
    await expect(keep).toBeDisabled();
  };
  await start(1);
  await expect(cancelled(1)).toBeVisible();
  await expect(retry).toHaveCount(0);
  await expect(item(page, 4)).toBeVisible();

  await start(2);
  await button(page, "Reload short table").click();
  await expect(item(page, 4)).toHaveCount(0);
  await swipe(page, item(page, 101), 75);
  await expect(button(page, "Flag 101")).toBeVisible();
  await expect(cancelled(2)).toBeVisible();
  await expect(button(page, "Flag 101")).toBeVisible();
  await button(page, "Flag 101").click();
  await expect(page.getByText("Performed Flag 101 (3)")).toBeVisible();
});

test("touch swipes, wheel and vertical pans preserve reuse and selection", async ({ page }) => {
  await openPreview(page, item(page, 1), previewPath);
  await item(page, 1).click();
  const list = viewport(page);
  const scrollTop = () => list.evaluate((element) => element.scrollTop);
  await list.hover();
  await page.mouse.wheel(0, 2000);
  await expect(item(page, 32)).toBeInViewport();
  await expect(page.getByText("Reused a table cell")).toBeVisible();
  await swipe(page, item(page, 32), -85);
  await expect(button(page, "Archive 32")).toBeVisible();
  await button(page, "Archive 32").click();
  await expect(page.getByText("Performed Archive 32 (1)")).toBeVisible();
  await expect(page.getByText("Selected 1 (1)")).toBeVisible();
  await list.hover();
  await page.mouse.wheel(0, -2000);
  await expect.poll(scrollTop).toBe(0);
  await expect(item(page, 1)).toBeInViewport();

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
  const { x, y, width } = await list.boundingBox();
  await slide(x + 22, y + 24, 90, 0, "touchCancel");
  await expect(button(page, "Flag 1")).toHaveCount(0);
  await slide(x + 22, y + 24, 90, 0);
  await expect(button(page, "Flag 1")).toBeVisible();

  await slide(x + width / 2, y + 210, 0, -164);
  await expect.poll(scrollTop).toBeGreaterThan(72);
  await expect(item(page, 1)).toHaveCount(0);
  await expect(button(page, "Flag 1")).toHaveCount(0);
  await expect(page.getByText("Selected 1 (1)")).toBeVisible();
});

test("pull-to-refresh and row swipes coexist on the same table", async ({ page }) => {
  await openPreview(page, item(page, 1), previewPath);
  const list = viewport(page);
  await expect(list).toHaveAttribute("data-pull-at-top", "");
  await swipe(page, item(page, 1), -75);
  await expect(button(page, "Archive 1")).toBeVisible();
  await expect(page.getByText("Refreshes: 0", { exact: true })).toBeVisible();
  await button(page, "Archive 1").click();

  const { x, y, width } = await list.boundingBox();
  await page.mouse.move(x + width / 2, y + 18);
  await page.mouse.down();
  await page.mouse.move(x + width / 2, y + 104, { steps: 10 });
  await page.mouse.up();
  await expect(page.getByText("Refreshes: 1", { exact: true })).toBeVisible();
  await expect(button(page, "Hide row actions")).toHaveCount(0);

  await swipe(page, item(page, 1), 75);
  await expect(button(page, "Flag 1")).toBeVisible();
  await button(page, "Flag 1").click();
  await expect(page.getByText("Performed Flag 1 (2)", { exact: true })).toBeVisible();
  await expect(page.getByText("Refreshes: 1", { exact: true })).toBeVisible();
});

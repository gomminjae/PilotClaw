import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test.use({ viewport: { width: 520, height: 950 }, hasTouch: true, colorScheme: "light" });

const button = (page, name) => page.getByRole("button", { name, exact: true });
const text = (page, name) => page.getByText(name, { exact: true });
const handle = (page) => page.locator(".gesture-surface");

async function launch(page, info) {
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  await openPreview(page, button(page, "Open sheet"), `${path}${path.includes("?") ? "&" : "?"}width=390&height=760`);
}

async function dragSheet(page, distance, touch) {
  const { x, y, width, height } = await handle(page).boundingBox();
  const start = { x: x + width / 2, y: y + height / 2 };
  if (touch) {
    await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [start] });
    for (let step = 1; step <= 6; step++) {
      await touch.send("Input.dispatchTouchEvent", {
        type: "touchMove", touchPoints: [{ ...start, y: start.y + distance * step / 6 }],
      });
    }
    await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  } else {
    await page.mouse.move(start.x, start.y);
    await page.mouse.down();
    await page.mouse.move(start.x, start.y + distance, { steps: 6 });
    await page.mouse.up();
  }
}

async function expectHandleAt(page, top) {
  const canvas = await page.locator("#preview").boundingBox();
  await expect.poll(async () => {
    const bounds = await handle(page).boundingBox();
    return bounds && bounds.y - canvas.y;
  }).toBeCloseTo(top);
}

test("Boolean sheet keeps a visible, inert presenter and resizes without losing state", async ({ page }, info) => {
  await launch(page, info);
  const scroll = page.locator("#scroll-viewport");
  const name = page.getByRole("textbox", { name: "Collection name", exact: true });
  const open = button(page, "Open sheet");
  await name.fill("My collection");
  await scroll.evaluate((node) => { node.scrollTop = 35; });
  await expect.poll(() => scroll.evaluate((node) => node.scrollTop)).toBe(35);
  const background = await button(page, "Background taps: 0").boundingBox();

  await open.focus({ preventScroll: true });
  await page.keyboard.press("Enter");
  await expect(text(page, "Sheet presented")).toBeVisible();
  await expect(text(page, "Fixed detent")).toBeVisible();
  await expect(name).toHaveCount(0);
  await expect(open).toHaveCount(0);
  await expect(button(page, "Marks: 0")).toBeFocused();
  await expectHandleAt(page, 430);

  const [dimmed, panel, corner, grabber, bottom] = await canvasPixels(page, [
    [5, 50], [20, 680], [5, 432], [195, 442], [5, 750],
  ]);
  expect(dimmed[1]).toBeGreaterThan(100);
  expect(dimmed[1]).toBeLessThan(204);
  expect(corner).toEqual(dimmed);
  expect(panel).toEqual([255, 204, 102]);
  expect(grabber).not.toEqual(panel);
  expect(bottom).toEqual(panel);

  await page.mouse.click(background.x + background.width / 2, background.y + background.height / 2);
  await page.mouse.wheel(0, 180);
  await expect.poll(() => scroll.evaluate((node) => node.scrollTop)).toBe(35);
  await button(page, "Marks: 0").click();
  const touch = await page.context().newCDPSession(page);
  await dragSheet(page, -80, touch);
  await expect(text(page, "Medium detent")).toBeVisible();
  await expectHandleAt(page, 386);
  await expect(button(page, "Marks: 1")).toBeVisible();
  await button(page, "Set large").click();
  await expect(text(page, "Large detent")).toBeVisible();
  await expectHandleAt(page, 12);
  await dragSheet(page, 80);
  await expect(text(page, "Medium detent")).toBeVisible();
  await expectHandleAt(page, 386);
  await dragSheet(page, 80);
  await expect(text(page, "Fixed detent")).toBeVisible();
  await expectHandleAt(page, 430);
  await dragSheet(page, 85);
  await expect(text(page, "Sheet presented")).toBeVisible();
  await expect(page.locator("body")).toBeFocused();
  await button(page, "Unlock drag dismissal").click();
  await dragSheet(page, 85);

  await expect(open).toBeFocused();
  await expect(name).toHaveValue("My collection");
  await expect.poll(() => scroll.evaluate((node) => node.scrollTop)).toBe(35);
  await expect(button(page, "Background taps: 0")).toBeVisible();
  await expect(text(page, "Sheet dismissals: 1")).toBeVisible();

  await open.click();
  await expect(button(page, "Marks: 0")).toBeVisible();
  await button(page, "Close sheet").click();
  await expect(text(page, "Sheet dismissals: 2")).toBeVisible();

  await open.click();
  await page.evaluate(() => {
    const outside = document.createElement("button");
    outside.textContent = "Outside preview";
    document.body.prepend(outside);
    outside.focus({ preventScroll: true });
  });
  await button(page, "Close by binding").evaluate((control) => control.click());
  await expect(text(page, "Sheet dismissals: 3")).toBeVisible();
  await expect(button(page, "Outside preview")).toBeFocused();
});

test("nested options stay with their sheet and a binding can close the presenter", async ({ page }, info) => {
  await launch(page, info);
  await button(page, "Open sheet").click();
  const openNested = button(page, "Open nested sheet");
  await openNested.click();
  await expect(button(page, "Close nested sheet")).toBeFocused();
  await expect(openNested).toHaveCount(0);
  await expectHandleAt(page, 620);
  expect(await canvasPixels(page, [[5, 622], [195, 632], [195, 752]])).toEqual([
    [102, 153, 255], [102, 153, 255], [102, 153, 255],
  ]);

  await button(page, "Close nested sheet").click();
  await expect(openNested).toBeFocused();
  await expectHandleAt(page, 430);
  await button(page, "Close by binding").click();
  await expect(text(page, "Sheet dismissals: 1")).toBeVisible();
});

test("item value updates preserve identity while replacement and reopening reset it", async ({ page }, info) => {
  await launch(page, info);
  const open = button(page, "Open item A");
  await open.click();
  await expect(text(page, "Item A")).toBeVisible();
  await expectHandleAt(page, 386);
  await dragSheet(page, -75);
  await expectHandleAt(page, 12);
  await button(page, "Item marks: 0").click();
  await button(page, "Update item").click();
  await expect(text(page, "Updated A")).toBeVisible();
  await expect(button(page, "Item marks: 1")).toBeVisible();
  await expectHandleAt(page, 12);

  await button(page, "Replace with B").click();
  await expect(text(page, "Item B")).toBeVisible();
  await expect(button(page, "Item marks: 0")).toBeVisible();
  await expectHandleAt(page, 386);
  await button(page, "Close item").click();
  await expect(open).toBeFocused();
  await expect(text(page, "Item dismissals: 2")).toBeVisible();

  await open.click();
  await expect(text(page, "Item A")).toBeVisible();
  await expect(button(page, "Item marks: 0")).toBeVisible();
  await dragSheet(page, 80);
  await expect(text(page, "Item dismissals: 3")).toBeVisible();
});

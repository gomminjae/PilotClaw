import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test.use({ viewport: { width: 520, height: 950 }, hasTouch: true, colorScheme: "light" });

const button = (page, name) => page.getByRole("button", { name, exact: true });
const item = (page, name) => page.getByRole("menuitem", { name, exact: true });
const text = (page, name) => page.getByText(name, { exact: true });

async function launch(page, info) {
  const path = info.project.name.endsWith("-export") ? "/?" : "/?app=ios&";
  await openPreview(page, button(page, "Show alert"), `${path}width=390&height=760`);
}

async function outside(page) {
  const canvas = await page.locator("#preview").boundingBox();
  await page.mouse.click(canvas.x + 8, canvas.y + 8);
}

test("alert and confirmation actions update bindings and honor cancel and destructive roles", async ({ page }, info) => {
  await launch(page, info);
  const openAlert = button(page, "Show alert");
  await openAlert.press("Enter");
  const alert = page.getByRole("alertdialog", { name: "Delete document?" });
  await expect(alert).toHaveAttribute("aria-modal", "true");
  await expect(text(page, "Field notes will be removed.")).toBeVisible();
  await expect(button(page, "Background taps: 0")).toHaveCount(0);
  await expect(button(page, "Keep document")).toBeFocused();
  await page.keyboard.press("Tab");
  await expect(button(page, "Delete")).toBeFocused();
  await outside(page);
  await expect(alert).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(openAlert).toBeFocused();
  await expect(text(page, "Cancellations: 1")).toBeVisible();
  await expect(text(page, "Presented: no")).toBeVisible();

  await openAlert.click();
  await button(page, "Delete").click();
  await expect(text(page, "Deleted Field notes")).toBeVisible();
  await expect(text(page, "Presented: no")).toBeVisible();

  const openDialog = button(page, "Show confirmation");
  await openDialog.click();
  const dialog = page.getByRole("dialog", { name: "File actions" });
  await expect(dialog).toBeVisible();
  await expect(text(page, "File actions")).toHaveCount(0);
  await expect(text(page, "Choose what to do with this file.")).toBeVisible();
  await expect(button(page, "Unavailable")).toBeDisabled();
  const [scrim, panel] = await canvasPixels(page, [[1, 1], [40, 742]]);
  expect(scrim[0]).toBeLessThan(panel[0]);
  await outside(page);
  await expect(dialog).toHaveCount(0);
  await expect(openDialog).toBeFocused();
  await expect(text(page, "Cancellations: 2")).toBeVisible();
  await expect(text(page, "Presented: no")).toBeVisible();

  await openDialog.click();
  await button(page, "Dismiss options").click();
  await expect(text(page, "Cancellations: 3")).toBeVisible();
  await openDialog.click();
  await button(page, "Archive").click();
  await expect(text(page, "Archived")).toBeVisible();
  await expect(text(page, "Presented: no")).toBeVisible();
  await expect(button(page, "Background taps: 0")).toBeVisible();
});

test("Boolean and item popovers attach to their source and dismiss through the environment or backdrop", async ({ page }, info) => {
  await launch(page, info);
  const open = button(page, "Show popover");
  const anchor = await open.boundingBox();
  await open.click();
  const dialog = page.getByRole("dialog", { name: "Popover" });
  await expect(dialog).toBeVisible();
  await expect(text(page, "Document details")).toBeVisible();
  const marks = button(page, "Marks: 0");
  await expect(marks).toBeFocused();
  const bounds = await marks.boundingBox();
  expect(bounds.y).toBeGreaterThan(anchor.y + anchor.height);
  await marks.click();
  await expect(button(page, "Marks: 1")).toBeVisible();
  await button(page, "Close details").click();
  await expect(open).toBeFocused();
  await expect(text(page, "Presented: no")).toBeVisible();
  await open.click();
  await expect(marks).toBeVisible();
  await outside(page);
  await expect(open).toBeFocused();
  await expect(text(page, "Presented: no")).toBeVisible();

  const openItem = button(page, "Show item popover");
  await openItem.click();
  await expect(text(page, "Field notes")).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(openItem).toBeFocused();
  await expect(text(page, "Presented: no")).toBeVisible();
});

test("Menu supports keyboard navigation and nested action dismissal", async ({ page }, info) => {
  await launch(page, info);
  const open = button(page, "More actions");
  await expect(open).toHaveAttribute("aria-haspopup", "menu");
  await open.press("Enter");
  await expect(page.getByRole("menu", { name: "More actions" })).toBeVisible();
  await expect(item(page, "Duplicate")).toBeFocused();
  await expect(item(page, "Move")).toBeDisabled();
  await page.keyboard.press("ArrowDown");
  await expect(item(page, "Export")).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(item(page, "Plain text")).toBeFocused();
  await page.keyboard.press("Escape");
  await expect(item(page, "Export")).toBeFocused();
  await page.keyboard.press("ArrowUp");
  await page.keyboard.press("Enter");
  await expect(text(page, "Duplicated")).toBeVisible();
  await expect(open).toBeFocused();

  await open.click();
  await item(page, "Export").click();
  await item(page, "Plain text").click();
  await expect(text(page, "Exported")).toBeVisible();
  await expect(open).toBeFocused();
});

test("context menus open with right-click, keyboard, and touch long press", async ({ page }, info) => {
  await launch(page, info);
  const target = button(page, "Context actions for Document row");
  const bounds = await target.boundingBox();
  const center = { x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2 };
  const menu = page.getByRole("menu", { name: "Context actions" });

  await page.mouse.click(center.x, center.y, { button: "right" });
  await expect(item(page, "Rename")).toBeFocused();
  await item(page, "Rename").click();
  await expect(text(page, "Renamed")).toBeVisible();
  await expect(target).toBeFocused();

  await page.keyboard.press("Shift+F10");
  await expect(menu).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(target).toBeFocused();

  const touch = await page.context().newCDPSession(page);
  await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [center] });
  await expect(menu).toBeVisible();
  await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await item(page, "Remove").click();
  await expect(text(page, "Removed")).toBeVisible();
  await expect(target).toBeFocused();
});

import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("full-screen covers isolate input and restore the presenting view", async ({ page }, info) => {
  await page.emulateMedia({ colorScheme: "light" });
  const name = page.getByRole("textbox", { name: "Collection name", exact: true });
  const open = page.getByRole("button", { name: "Open cover", exact: true });
  const viewport = page.locator("#scroll-viewport");
  await openPreview(page, name, info.project.name.endsWith("-export") ? "/" : "/?app=ios");
  await name.fill("Personal collection");
  await open.scrollIntoViewIfNeeded();
  const scrollBefore = await viewport.evaluate((node) => node.scrollTop);
  expect(scrollBefore).toBeGreaterThan(0);

  await open.focus({ preventScroll: true });
  await page.keyboard.press("Enter");
  await expect(page.getByText("Full-screen cover", { exact: true })).toBeVisible();
  await expect(name).toHaveCount(0);
  await expect(open).toHaveCount(0);
  expect(await canvasPixels(page, [[4, 4]])).toEqual([[255, 255, 255]]);
  const parentMarks = page.getByRole("button", { name: "Parent marks: 0", exact: true });
  await expect(parentMarks).toBeFocused();
  await parentMarks.click({ position: { x: 3, y: 3 } });

  const openItem = page.getByRole("button", { name: "Open item A", exact: true });
  await openItem.click();
  await expect(page.getByText("Item A", { exact: true })).toBeVisible();
  await expect(openItem).toHaveCount(0);
  await page.getByRole("button", { name: "Item marks: 0", exact: true }).click();
  await expect(page.getByRole("button", { name: "Item marks: 1", exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Replace with B", exact: true }).click();
  await expect(page.getByText("Item B", { exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Item marks: 0", exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Close item", exact: true }).click();
  await expect(page.getByRole("button", { name: "Parent marks: 1", exact: true })).toBeVisible();
  await expect(openItem).toBeFocused();
  await expect(page.getByText("Item dismissals: 2", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Close cover", exact: true }).click();
  await expect(open).toBeFocused();
  await expect(name).toHaveValue("Personal collection");
  await expect(page.getByText("Main dismissals: 1", { exact: true })).toBeVisible();
  await expect(viewport).toHaveJSProperty("scrollTop", scrollBefore);
  await open.click();
  await expect(parentMarks).toBeVisible();
});

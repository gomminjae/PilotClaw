import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

const path = "/?height=800";
const label = (page, text) => page.getByText(text, { exact: true });
const button = (page, name) => page.getByRole("button", { name, exact: true });
const open = (page, previewPath = path) => openPreview(page, button(page, "Insert pencil"), previewPath);
const storedRecord = (page) => page.evaluate(() => {
  const key = Object.keys(localStorage).find((key) => key.startsWith("pilotclaw.swiftdata:"));
  return { key, bytes: localStorage.getItem(key) };
});

test("inserts, merges edits, and deletes across reloads with stable row IDs", async ({ page }) => {
  await open(page);
  await expect(label(page, "Saved: empty")).toBeVisible();
  await button(page, "Insert pencil").click();
  await expect(label(page, "Saved: Pencil")).toBeVisible();
  const firstID = await page.getByText(/^ID: /).textContent();
  expect(firstID).not.toBe("ID: none");

  await page.reload();
  await expect(label(page, "Saved: Pencil")).toBeVisible();
  await expect(label(page, "Note: Bin A")).toBeVisible();
  await expect(label(page, firstID)).toBeVisible();
  await expect(label(page, "Values: true")).toBeVisible();
  await expect(label(page, "Transient: false")).toBeVisible();
  await button(page, "Merge edits").click();
  await expect(label(page, "Saved: Colored pencil")).toBeVisible();
  await expect(label(page, "Note: nil")).toBeVisible();

  await page.reload();
  await expect(label(page, "Saved: Colored pencil")).toBeVisible();
  await expect(label(page, "Note: nil")).toBeVisible();
  await expect(label(page, firstID)).toBeVisible();
  await expect(label(page, "Values: true")).toBeVisible();
  await button(page, "Delete pencil").click();
  await expect(label(page, "Saved: empty")).toBeVisible();
  await page.reload();
  await expect(label(page, "Saved: empty")).toBeVisible();
});

test("separates previews on the same origin, names, and explicit store URLs", async ({ page, context }) => {
  await open(page);
  await button(page, "Insert pencil").click();
  await expect(label(page, "Saved: Pencil")).toBeVisible();
  await button(page, "Mark other stores").click();
  await expect(label(page, "Stores: Marker 1 / Marker 2 / Marker 3")).toBeVisible();
  await expect(label(page, "Existing URL reader: 1")).toBeVisible();

  const other = await context.newPage();
  await open(other, `/other${path}`);
  await expect(label(other, "Saved: empty")).toBeVisible();
  await expect(label(other, "Existing URL reader: 0")).toBeVisible();
  await button(other, "Insert pencil").click();
  await expect(label(other, "Saved: Pencil")).toBeVisible();
  await button(other, "Update pencil").click();
  await expect(label(other, "Saved: Blue pencil")).toBeVisible();

  await page.reload();
  await expect(label(page, "Saved: Pencil")).toBeVisible();
  await expect(label(page, "Stores: Marker 1 / Marker 2 / Marker 3")).toBeVisible();
  await expect(label(page, "Existing URL reader: 1")).toBeVisible();
});

test("allows a second tab to read but requires reopening it to take over writing", async ({ page, context }) => {
  await open(page);
  await button(page, "Insert pencil").click();
  await expect(label(page, "Saved: Pencil")).toBeVisible();
  const contender = await context.newPage();
  await open(contender);
  await expect(label(contender, "Saved: Pencil")).toBeVisible();

  await button(page, "Merge edits").click();
  await expect(label(page, "Saved: Colored pencil")).toBeVisible();
  await button(contender, "Update pencil").click();
  await expect(contender.getByText(/Another preview holds the SwiftData write lock/)).toBeVisible();
  await expect(label(contender, "Pending: true")).toBeVisible();
  await expect(label(contender, "Saved: Colored pencil")).toBeVisible();
  await button(contender, "Roll back").click();
  await expect(label(contender, "Pending: false")).toBeVisible();

  await page.close();
  await contender.reload();
  await expect(label(contender, "Saved: Colored pencil")).toBeVisible();
  await button(contender, "Update pencil").click();
  await expect(label(contender, "Saved: Blue pencil")).toBeVisible();
});

test("preserves committed bytes on browser quota and preview size failures", async ({ page }) => {
  await open(page);
  await button(page, "Insert pencil").click();
  await expect(label(page, "Saved: Pencil")).toBeVisible();
  const original = await storedRecord(page);
  const reachedQuota = await page.evaluate(() => {
    // Fill the Chrome origin up to its quota while leaving existing keys intact.
    let lower = 0;
    let upper = 8 * 1024 * 1024;
    while (upper - lower > 1024) {
      const length = Math.floor((lower + upper) / 2);
      try {
        localStorage.setItem("quota-test", "x".repeat(length));
        lower = length;
      } catch (error) {
        if (error.name !== "QuotaExceededError") throw error;
        upper = length;
      }
    }
    return lower > 0 && upper < 8 * 1024 * 1024;
  });
  expect(reachedQuota).toBe(true);
  await button(page, "Grow record").click();
  await expect(page.getByText(/browser storage quota/)).toBeVisible();
  await expect(label(page, "Pending: true")).toBeVisible();
  expect(await storedRecord(page)).toEqual(original);

  await page.evaluate(() => localStorage.removeItem("quota-test"));
  await button(page, "Roll back").click();
  await expect(label(page, "Pending: false")).toBeVisible();
  await button(page, "Oversize record").click();
  await expect(page.getByText(/browser storage quota/)).toBeVisible();
  await expect(label(page, "Pending: true")).toBeVisible();
  expect(await storedRecord(page)).toEqual(original);
  await page.reload();
  await expect(label(page, "Saved: Pencil")).toBeVisible();
});

test("reports corruption and incompatible schemas without replacing the stored snapshot", async ({ page }) => {
  await open(page);
  await button(page, "Insert pencil").click();
  await expect(label(page, "Saved: Pencil")).toBeVisible();
  const { key, bytes } = await storedRecord(page);

  await page.evaluate((key) => localStorage.setItem(key, "{broken"), key);
  await button(page, "Fetch rows").click();
  await expect(page.getByText(/SwiftData store is corrupted/)).toBeVisible();
  await expect(label(page, "Saved: Pencil")).toBeVisible();
  await page.reload();
  await expect(page.getByText(/^Open failed: .*store is corrupted/)).toBeVisible();
  expect((await storedRecord(page)).bytes).toBe("{broken");

  const incompatible = bytes.replace('"title":"String"', '"title":"Data"');
  expect(incompatible).not.toEqual(bytes);
  await page.evaluate(({ key, value }) => localStorage.setItem(key, value), { key, value: incompatible });
  await page.reload();
  await expect(page.getByText(/^Open failed: .*incompatible schema/)).toBeVisible();
  expect((await storedRecord(page)).bytes).toBe(incompatible);

  await page.evaluate(({ key, bytes }) => localStorage.setItem(key, bytes), { key, bytes });
  await page.reload();
  await expect(label(page, "Saved: Pencil")).toBeVisible();
});

test("reports unavailable browser storage when access is denied", async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(window, "localStorage", {
      get() { throw new DOMException("Storage disabled for this preview", "SecurityError"); },
    });
  });
  await open(page);
  await expect(page.getByText(/^Open failed: .*browser storage is unavailable/)).toBeVisible();
});

import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test.beforeEach(async ({ page }, info) => {
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  await openPreview(page, page.getByRole("textbox", { name: "Flag field" }), path);
});

test("synchronizes Bool and enum focus through pointer, Tab and Swift actions", async ({ page }) => {
  const flag = page.getByRole("textbox", { name: "Flag field" });
  const title = page.getByRole("textbox", { name: "Title field" });
  const notes = page.getByRole("textbox", { name: "Notes field" });
  const plain = page.getByRole("textbox", { name: "Unbound field" });
  const button = (name) => page.getByRole("button", { name, exact: true });
  const flagOff = page.getByText("Flag inactive", { exact: true });
  const fieldState = (value) => page.getByText(`Field: ${value}`, { exact: true });

  await button("Focus flag").click();
  await expect(flag).toBeFocused();
  await expect(page.getByText("Flag active", { exact: true })).toBeVisible();
  // Dispatch the action without moving DOM focus first, so Swift must perform the blur.
  await button("Clear flag").evaluate((element) => element.click());
  await expect(flag).not.toBeFocused();
  await expect(flagOff).toBeVisible();

  await flag.click();
  await expect(page.getByText("Flag active", { exact: true })).toBeVisible();
  await page.keyboard.press("Tab");
  await expect(title).toBeFocused();
  await expect(flagOff).toBeVisible();
  await expect(fieldState("title")).toBeVisible();
  await page.keyboard.press("Tab");
  await expect(notes).toBeFocused();
  await expect(fieldState("notes")).toBeVisible();
  await page.keyboard.press("Shift+Tab");
  await expect(title).toBeFocused();
  await expect(fieldState("title")).toBeVisible();

  await notes.click();
  await expect(notes).toBeFocused();
  await expect(fieldState("notes")).toBeVisible();
  await page.keyboard.type("Draft");
  await expect(notes).toHaveValue("Draft");
  await expect(notes).toBeFocused();
  await button("Focus title").evaluate((element) => element.click());
  await expect(title).toBeFocused();
  await expect(fieldState("title")).toBeVisible();
  await button("Clear field").evaluate((element) => element.click());
  await expect(title).not.toBeFocused();
  await expect(fieldState("none")).toBeVisible();

  await button("Focus flag").click();
  await expect(flag).toBeFocused();
  await button("Focus title").evaluate((element) => element.click());
  await expect(title).toBeFocused();
  await expect(flagOff).toBeVisible();
  await expect(fieldState("title")).toBeVisible();

  await plain.click();
  await expect(fieldState("none")).toBeVisible();
  await plain.fill("Ordinary text");
  await button("Clear field").evaluate((element) => element.click());
  await expect(plain).toBeFocused();
  await expect(plain).toHaveValue("Ordinary text");
  await button("Clear flag").press("Enter");
  await expect(button("Clear flag")).toBeFocused();
});

test("retains suspended focus assignments and clears focus when a field becomes unavailable", async ({ page }) => {
  const title = page.getByRole("textbox", { name: "Title field" });
  const notes = page.getByRole("textbox", { name: "Notes field" });
  await page.getByRole("button", { name: "Focus notes later" }).click();
  await title.fill("Edited during the task");
  await expect(title).toHaveValue("Edited during the task");
  await expect(page.getByText("Field: title", { exact: true })).toBeVisible();
  await expect(notes).toBeFocused();
  await expect(page.getByText("Field: notes", { exact: true })).toBeVisible();

  await title.click();
  await expect(page.getByText("Field: title", { exact: true })).toBeVisible();
  const toggle = page.getByRole("button", { name: "Toggle title availability" });
  await toggle.evaluate((element) => element.click());
  await expect(title).toBeDisabled();
  await expect(title).not.toBeFocused();
  await expect(page.getByText("Field: none", { exact: true })).toBeVisible();
  await toggle.click();
  await expect(title).toBeEnabled();
  await expect(title).not.toBeFocused();
});

test("clears focus across tabs while retaining form values and the other tab's navigation", async ({ page }) => {
  const title = page.getByRole("textbox", { name: "Title field" });
  const form = page.getByRole("button", { name: "Form", exact: true });
  const records = page.getByRole("button", { name: "Records", exact: true });
  await title.fill("Retained title");
  await expect(page.getByText("Field: title", { exact: true })).toBeVisible();
  await records.evaluate((element) => element.click());
  await expect(title).toHaveCount(0);
  const record = page.getByRole("button", { name: "Open record" });
  await record.press("Enter");
  await page.getByRole("button", { name: "Marks: 0", exact: true }).press("Enter");

  await form.evaluate((element) => element.click());
  await expect(title).toHaveValue("Retained title");
  await expect(title).not.toBeFocused();
  await expect(page.getByText("Field: none", { exact: true })).toBeVisible();
  await records.click();
  await expect(page.getByRole("button", { name: "Marks: 1", exact: true })).toBeFocused();
  await page.getByRole("button", { name: "Back", exact: true }).press("Enter");
  await expect(record).toBeFocused();
});

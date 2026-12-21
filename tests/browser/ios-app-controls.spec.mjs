import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("edits multiple lines and retains each tab's state while changing selections", async ({ page }, info) => {
  const draft = page.getByRole("textbox", { name: "Draft text" });
  const priority = page.getByRole("combobox", { name: "Priority" });
  const draftTab = page.getByRole("button", { name: "Draft", exact: true });
  const organizerTab = page.getByRole("button", { name: "Organizer", exact: true });
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  await openPreview(page, draft, path);
  await expect(draftTab).toHaveAttribute("aria-pressed", "true");

  await draft.fill("첫 줄");
  await draft.press("End");
  await draft.press("Enter");
  await draft.pressSequentially("Second line");
  await expect(draft).toHaveValue("첫 줄\nSecond line");
  await priority.selectOption({ label: "Later" });
  await expect(page.getByText("Priority: Later", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Lock draft" }).click();
  await expect(draft).toBeDisabled();
  await expect(priority).toBeDisabled();
  await page.getByRole("button", { name: "Unlock draft" }).click();
  await expect(draft).toBeEnabled();

  await page.getByRole("button", { name: "Open organizer" }).click();
  await expect(organizerTab).toHaveAttribute("aria-pressed", "true");
  await expect(draft).toHaveCount(0);
  const title = page.getByRole("button", { name: "Title", exact: true });
  await title.press("Enter");
  await expect(title).toHaveAttribute("aria-pressed", "true");
  await expect(page.getByText("By title", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Archive", exact: true }).click();
  await expect(page.getByText("Archived notes", { exact: true })).toBeVisible();

  await draftTab.click();
  await expect(draft).toHaveValue("첫 줄\nSecond line");
  await expect(priority).toHaveValue("1");
  await organizerTab.click();
  await expect(title).toHaveAttribute("aria-pressed", "true");
  await expect(page.getByText("Archived notes", { exact: true })).toBeVisible();
});

test("keeps a pushed destination and its state when switching tabs", async ({ page }, info) => {
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  const draft = page.getByRole("textbox", { name: "Draft text" });
  const organizer = page.getByRole("button", { name: "Organizer", exact: true });
  await openPreview(page, draft, path);

  await organizer.click();
  await page.getByRole("button", { name: "Open note detail" }).click();
  await page.getByRole("button", { name: "Add mark" }).click();
  await expect(page.getByText("Marks: 1", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Draft", exact: true }).click();
  await expect(draft).toBeVisible();
  await organizer.click();
  await expect(page.getByText("Marks: 1", { exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Back" }).click();
  await expect(page.getByRole("button", { name: "Open note detail" })).toBeVisible();
});

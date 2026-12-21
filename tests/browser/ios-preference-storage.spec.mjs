import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("shares app preferences across tabs and restores the draft only in its own tab", async ({ page }, info) => {
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  const count = page.getByText("Saved count: 0", { exact: true });
  await openPreview(page, count, path);

  const other = await page.context().newPage();
  await openPreview(other, other.getByText("Saved count: 0", { exact: true }), path);
  const draft = page.getByRole("textbox", { name: "Draft" });

  await draft.fill("별도 초안");
  await page.getByRole("button", { name: "Increment count" }).click();
  await page.getByRole("button", { name: "Change mode" }).click();
  await page.getByRole("button", { name: "Add note" }).click();

  await expect(other.getByText("Saved count: 1", { exact: true })).toBeVisible();
  await expect(other.getByText("Mode: detailed", { exact: true })).toBeVisible();
  await expect(other.getByRole("textbox", { name: "Draft" })).toHaveValue("");
  await expect(other.getByText("No note", { exact: true })).toBeVisible();

  await page.reload();
  await expect(page.getByText("Saved count: 1", { exact: true })).toBeVisible();
  await expect(page.getByText("Mode: detailed", { exact: true })).toBeVisible();
  await expect(draft).toHaveValue("별도 초안");
  await expect(page.getByText("A local note", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Remove note" }).click();
  await page.reload();
  await expect(page.getByText("No note", { exact: true })).toBeVisible();
});

import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("saves, filters, sorts, and rolls back SwiftData records", async ({ page }) => {
  const save = page.getByRole("button", { name: "Save changes" });
  const edit = page.getByRole("button", { name: "Edit pencil" });
  const unassign = page.getByRole("button", { name: "Unassign pencil" });
  const remove = page.getByRole("button", { name: "Delete pencil" });
  const rollback = page.getByRole("button", { name: "Roll back" });

  async function expectReport(...lines) {
    for (const line of lines) {
      await expect(page.getByText(line, { exact: true })).toBeVisible();
    }
  }

  await openPreview(page, save, "/?app=ios&height=530");
  await expectReport("Schema: Shelf, Supply", "Pending: Paper, Pencil", "Saved: empty",
    "Isolated: empty", "Unassigned: Eraser", "Changes: true", "Writer identity: true");

  await save.click();
  await expectReport("Saved: Paper, Pencil", "Changes: false", "Separate reader: true");

  await edit.click();
  await expectReport("Pending: Pencil, Paper", "Saved: Paper, Pencil", "Changes: true");
  await unassign.click();
  await expectReport("Pending: Paper", "Unassigned: Eraser, Pencil", "Saved: Paper, Pencil");

  await rollback.click();
  await expectReport("Pending: Paper, Pencil", "Unassigned: Eraser", "Writer identity: true", "Changes: false");

  await edit.click();
  await save.click();
  await expectReport("Saved: Pencil, Paper", "Changes: false");

  await remove.click();
  await expectReport("Pending: Paper", "Saved: Pencil, Paper", "Changes: true");
  await rollback.click();
  await expectReport("Pending: Pencil, Paper", "Writer identity: true", "Changes: false");

  await remove.click();
  await save.click();
  await expectReport("Pending: Paper", "Saved: Paper", "Isolated: empty", "Changes: false");

  await page.reload();
  await expectReport("Pending: Paper, Pencil", "Saved: empty", "Isolated: empty", "Changes: true");
});

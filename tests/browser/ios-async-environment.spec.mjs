import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("suspended view actions retain their own environment and dismiss their presentation", async ({ page }) => {
  const button = name => page.getByRole("button", { name, exact: true });
  const text = label => page.getByText(label, { exact: true });
  const open = button("Open modal");
  const asyncDismiss = button("Start async dismissal");
  const resume = button("Resume async dismissal");

  await openPreview(page, open);
  await expect(text("Host: root, presented: false")).toBeVisible();
  await button("Start sibling action").click();
  await expect(text("Sibling result: waiting")).toBeVisible();
  await open.click();
  await expect(text("Modal 1, presented: true")).toBeVisible();
  await asyncDismiss.click();
  await expect(text("Modal action: waiting")).toBeVisible();

  await button("Resume sibling action").click();
  await expect(text("Sibling action: sibling / sibling object")).toBeVisible();
  await expect(text("Modal action: waiting")).toBeVisible();
  await resume.click();
  await expect(text("Modal 1, presented: true")).toHaveCount(0);
  await expect(text("Modal result: modal 1 / modal object 1")).toBeVisible();
  await expect(text("Dismissals: 1")).toBeVisible();
  await expect(text("Host: root, presented: false")).toBeVisible();
});

test("a suspended dismissal can't close a later presentation at the same position", async ({ page }) => {
  const button = name => page.getByRole("button", { name, exact: true });
  const text = label => page.getByText(label, { exact: true });
  const open = button("Open modal");
  const close = button("Close immediately");

  await openPreview(page, open);
  await open.click();
  await button("Start async dismissal").click();
  await expect(text("Modal action: waiting")).toBeVisible();
  await close.click();
  await expect(text("Dismissals: 1")).toBeVisible();

  await open.click();
  await expect(text("Modal 2, presented: true")).toBeVisible();
  await button("Resume async dismissal").click();
  await expect(text("Modal action: modal 1 / modal object 1")).toBeVisible();
  await expect(text("Modal 2, presented: true")).toBeVisible();
  await close.click();
  await expect(text("Dismissals: 2")).toBeVisible();
});

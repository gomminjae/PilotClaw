import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("edits a masked field and keeps its value masked when it loses focus", async ({ page }, info) => {
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  const field = page.getByLabel("Passcode", { exact: true });
  await openPreview(page, field, path);
  await expect(field).toHaveAttribute("type", "password");

  await field.fill("WWWW");
  await expect(page.getByText("Passcode entered", { exact: true })).toBeVisible();
  await field.press("Tab");
  await expect(field).not.toBeFocused();
  const canvas = page.locator("#preview");
  const first = await canvas.screenshot();

  await field.fill("iiii");
  await expect(field).toHaveValue("iiii");
  await field.press("Tab");
  await expect(field).not.toBeFocused();
  expect(await canvas.screenshot()).toEqual(first);

  await page.getByRole("button", { name: "Lock entry" }).click();
  await expect(field).toBeDisabled();
  await page.getByRole("button", { name: "Clear" }).click();
  await expect(field).toHaveValue("");
  await expect(page.getByText("Empty", { exact: true })).toBeVisible();
});

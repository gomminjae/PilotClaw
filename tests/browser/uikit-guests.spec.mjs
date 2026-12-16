import { expect, test } from "@playwright/test";
import { canvasPixels, openPreview } from "./preview.mjs";

test("UIKit guest list adds a confirmed guest and resizes its button", async ({ page }) => {
  const name = page.getByRole("textbox", { name: "Guest name", exact: true });
  const confirmed = page.getByRole("switch", { name: "Confirmed", exact: true });
  const add = page.getByRole("button", { name: "Add guest", exact: true });
  const compact = page.getByRole("button", { name: "Use compact width", exact: true });
  const full = page.getByRole("button", { name: "Use full width", exact: true });
  const addWidth = () => add.evaluate((button) => button.getBoundingClientRect().width);

  await page.emulateMedia({ colorScheme: "light" });
  await openPreview(page, name);

  await test.step("Enable Add guest with a name and confirmation", async () => {
    await expect(page.getByText("Guests: 0", { exact: true })).toBeVisible();
    await expect(add).toBeDisabled();
    await expect(confirmed).toBeChecked({ checked: false });
    await name.fill("Ada");
    await expect(add).toBeDisabled();
    await confirmed.click();
    await expect(confirmed).toBeChecked();
    await expect(add).toBeEnabled();
  });

  await test.step("Add a guest and verify the count and cleared form", async () => {
    await add.click();
    await expect(page.getByText("Guests: 1", { exact: true })).toBeVisible();
    await expect(name).toHaveValue("");
    await expect(confirmed).toBeChecked({ checked: false });
    await expect(add).toBeDisabled();
  });

  await test.step("Change the Add guest width constraint", async () => {
    const fullWidth = await addWidth();
    await compact.click();
    await expect(full).toBeVisible();
    await expect(add).toBeVisible();
    await expect.poll(addWidth, { message: "Compact Add guest button width" }).toBeLessThan(fullWidth);
    await full.click();
    await expect.poll(addWidth, { message: "Restored Add guest button width" }).toBeCloseTo(fullWidth);
  });

  await test.step("Resolve the existing UIKit background after an appearance change", async () => {
    const background = async () => (await canvasPixels(page, [[12, 12]]))[0];
    await expect.poll(background).toEqual([255, 255, 255]);
    await page.emulateMedia({ colorScheme: "dark" });
    await expect.poll(background).toEqual([0, 0, 0]);
  });
});

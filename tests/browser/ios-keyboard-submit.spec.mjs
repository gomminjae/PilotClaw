import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("uses keyboard hints and submits text and secure fields through the correct scope", async ({ page }, info) => {
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  const email = page.getByRole("textbox", { name: "Email" });
  await openPreview(page, email, path);
  await expect(email).toHaveAttribute("inputmode", "email");
  await expect(email).toHaveAttribute("enterkeyhint", "go");

  await email.fill("sample@example.com");
  await email.press("Enter");
  await expect(page.getByText("sample@example.com", { exact: true })).toBeVisible();
  await expect(page.getByText("form", { exact: true })).toBeVisible();

  const pin = page.getByLabel("PIN", { exact: true });
  await expect(pin).toHaveAttribute("inputmode", "numeric");
  await expect(pin).toHaveAttribute("enterkeyhint", "done");
  await pin.fill("1234");
  await pin.press("Enter");
  await expect(page.getByText("PIN entered", { exact: true })).toBeVisible();
  await expect(page.getByText("form · form", { exact: true })).toBeVisible();

  const tags = page.getByRole("textbox", { name: "Tags" });
  await tags.fill("SwiftUI");
  await tags.press("Enter");
  await expect(page.getByText("form · form · tags", { exact: true })).toBeVisible();
});

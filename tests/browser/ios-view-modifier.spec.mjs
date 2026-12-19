import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("preserves wrapped controls and updates state in a main-actor view modifier", async ({ page }, info) => {
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  const turnOn = page.getByRole("button", { name: "Turn on", exact: true });
  const turnOff = page.getByRole("button", { name: "Turn off", exact: true });
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  await openPreview(page, turnOn, path);
  await expect(page.getByText("Recorded: 0", { exact: true })).toBeVisible();

  await turnOn.click();
  await expect(turnOff).toBeVisible();
  await expect(page.getByText("Recorded: 1", { exact: true })).toBeVisible();

  await turnOff.click();
  await expect(turnOn).toBeVisible();
  await expect(page.getByText("Recorded: 2", { exact: true })).toBeVisible();
  expect(errors).toEqual([]);
});

import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("stores generic passwords in one preview instance", async ({ page, context }, info) => {
  const path = info.project.name.endsWith("-export") ? "/" : "/?app=ios";
  const control = (target, name) => target.getByRole("button", { name, exact: true });
  const open = (target) => openPreview(target, control(target, "Read item"), path);
  async function act(target, name, report) {
    await control(target, name).click();
    await expect(target.getByText(report, { exact: true })).toBeVisible();
  }

  await open(page);
  await act(page, "Read item", "Read -25300");
  await act(page, "Update item", "Update -25300");
  await act(page, "Delete item", "Delete -25300");
  await act(page, "Add item", "Add 0");
  await act(page, "Read item", "Read 0,255,128");
  await act(page, "Read neighbors", "Neighbors -25300 / -25300");
  await act(page, "Add neighbors", "Added neighbors 0 / 0");
  await act(page, "Update item", "Update 0");
  await act(page, "Add item", "Add -25299");
  await act(page, "Check rejected writes", "Invalid -50, collision -25299");
  await act(page, "Read item", "Read 254,0");
  await act(page, "Read neighbors", "Neighbors 17 / 34");
  await act(page, "Update service", "Updated service 0");
  await act(page, "Read item", "Read 51");
  await act(page, "Read neighbors", "Neighbors 51 / 34");

  const second = await context.newPage();
  await open(second);
  await act(second, "Read item", "Read -25300");
  await act(second, "Read neighbors", "Neighbors -25300 / -25300");
  await act(second, "Add item", "Add 0");
  await act(second, "Read item", "Read 0,255,128");
  await second.close();

  await act(page, "Read item", "Read 51");
  await act(page, "Delete item", "Delete 0");
  await act(page, "Delete item", "Delete -25300");
  await act(page, "Read item", "Read -25300");
  await act(page, "Read neighbors", "Neighbors 51 / 34");
  await act(page, "Add item", "Add 0");
  await page.reload();
  await act(page, "Read item", "Read -25300");
  await act(page, "Read neighbors", "Neighbors -25300 / -25300");
});

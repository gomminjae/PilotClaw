import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("retains observable state and scopes typed environment objects", async ({ page }) => {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const text = (label) => page.getByText(label, { exact: true });
  await openPreview(page, text("Library: Field notes, page 1"));
  await expect(text("Draft: Draft, page 10")).toBeVisible();

  await page.getByRole("textbox", { name: "Library title" }).fill("Travel notes");
  await expect(text("Library: Travel notes, page 1")).toBeVisible();
  await button("Advance draft").click();
  await expect(text("Draft: Draft, page 11")).toBeVisible();
  await expect(text("Library: Travel notes, page 1")).toBeVisible();

  await button("Change draft seed").click();
  await expect(text("Draft: Draft, page 11")).toBeVisible();
  await button("Advance library").click();
  await expect(text("Library: Travel notes, page 2")).toBeVisible();
  await expect(text("Draft: Draft, page 11")).toBeVisible();

  await button("Read two later").click();
  await expect(text("Library: Travel notes, page 3")).toBeVisible();
  await expect(text("Library: Travel notes, page 4")).toBeVisible();
  await expect(text("Draft: Draft, page 11")).toBeVisible();
});

test("retracks replacement models and drops stale Observation registrations", async ({ page }) => {
  // A tap renders immediately. Count scheduler calls to detect stale observers even when the frame is correct.
  await page.addInitScript(() => {
    window.scheduledSwiftJobs = 0;
    const wrapped = new WeakSet();
    const track = (instantiate) => (source, imports) => {
      const tasks = imports?.pilotclaw_tasks;
      if (tasks && !wrapped.has(tasks)) {
        wrapped.add(tasks);
        const schedule = tasks.schedule;
        tasks.schedule = (...args) => {
          window.scheduledSwiftJobs++;
          return schedule(...args);
        };
      }
      return instantiate(source, imports);
    };
    WebAssembly.instantiate = track(WebAssembly.instantiate);
    WebAssembly.instantiateStreaming = track(WebAssembly.instantiateStreaming);
  });
  const button = (name) => page.getByRole("button", { name, exact: true });
  const text = (label) => page.getByText(label, { exact: true });
  const jobs = () => page.evaluate(() => window.scheduledSwiftJobs);

  await openPreview(page, text("Draft: Draft, page 10"));
  const initialJobs = await jobs();
  await button("Advance draft").click();
  await expect(text("Draft: Draft, page 11")).toBeVisible();
  await expect.poll(jobs).toBe(initialJobs + 1);

  await button("Replace draft").click();
  await expect(text("Draft: New draft, page 30")).toBeVisible();
  await button("Advance previous draft").click();
  await expect(text("Previous draft: page 12")).toBeVisible();
  await expect(text("Draft: New draft, page 30")).toBeVisible();
  expect(await jobs()).toBe(initialJobs + 1);

  await button("Advance draft").click();
  await expect(text("Draft: New draft, page 31")).toBeVisible();
  await expect.poll(jobs).toBe(initialJobs + 2);
  await button("Hide draft").click();
  await expect(text("Draft: New draft, page 31")).toHaveCount(0);
  await button("Advance previous draft").click();
  await expect(text("Previous draft: page 32")).toBeVisible();
  expect(await jobs()).toBe(initialJobs + 2);

  await button("Show draft").click();
  await expect(text("Draft: Draft, page 10")).toBeVisible();
  await button("Advance draft").click();
  await expect(text("Draft: Draft, page 11")).toBeVisible();
  await expect.poll(jobs).toBe(initialJobs + 3);
});

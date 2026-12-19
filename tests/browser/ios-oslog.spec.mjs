import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("routes Swift Logger records to the console and preserves preview frames", async ({ page }) => {
  const consoleMessages = [];
  page.on("console", message => consoleMessages.push(message));

  const write = page.getByRole("button", { name: "Write logs" });
  await openPreview(page, write);
  await expect(page.getByText("Log runs: 0")).toBeVisible();
  await write.click();
  await expect(page.getByText("Log runs: 1")).toBeVisible();

  const records = () => consoleMessages.filter(message => message.args().length === 3);
  await expect.poll(() => records().length).toBe(10);

  const named = { subsystem: "com.example.preview", category: "fixture" };
  const unnamed = { subsystem: "", category: "" };
  const expected = [
    ["debug", "trace", named, "trace message"],
    ["debug", "debug", named, 'Public: visible %c%s%d <b>literal</b>\nPILOTCLAW_FRAME {"error":"fake frame"}, visible-custom-value'],
    ["info", "info", named, "Auto: <private>, <private>, <private>, <private>"],
    ["log", "notice", named, "Scalars: 9000000000, -7, 2.5, true"],
    ["warning", "warning", named, "Redacted: <private>, <private>, <private>, <private>"],
    ["log", "default", unnamed, "default message"],
    ["info", "info", unnamed, "explicit level"],
    ["error", "error", unnamed, "error message"],
    ["error", "critical", unnamed, "critical message"],
    ["error", "fault", unnamed, "fault message"],
  ];
  const actual = await Promise.all(records().map(async message => [
    message.type(),
    ...await Promise.all(message.args().map(arg => arg.jsonValue())),
  ]));
  expect(actual).toEqual(expected.map(([type, level, source, text]) => [type, "%s", text, { level, ...source }]));
  expect(consoleMessages.map(message => message.text()).join("\n"))
    .not.toMatch(/hidden-string-value|hidden-custom-value|871206/);
});

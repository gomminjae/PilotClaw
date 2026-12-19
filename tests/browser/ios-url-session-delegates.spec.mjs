import { once } from "node:events";
import { createServer } from "node:http";
import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

test("delivers headers, paced body bytes and one terminal callback on the supplied queue", async ({ page }) => {
  const requests = [];
  const responses = new Map();
  const aborted = new Set();
  const first = Buffer.from([0, 255, 65]);
  const second = Buffer.from([2, 128, 66]);
  const server = createServer(({ url }, response) => {
    requests.push(url);
    responses.set(url, response);
    response.on("close", () => {
      if (!response.writableEnded) aborted.add(url);
    });
    if (url !== "/denied") response.setHeader("Access-Control-Allow-Origin", "*");
    response.setHeader("Access-Control-Expose-Headers", "X-Fixture");
    response.setHeader("X-Fixture", url.slice(1));
    response.setHeader("Cache-Control", "no-store");
    switch (url) {
      case "/empty":
        response.writeHead(204).end();
        break;
      case "/denied":
        response.writeHead(206).end(first);
        break;
      case "/buffered":
        response.writeHead(418).end(Buffer.from([0, 255, 1]));
        break;
      case "/stream":
      case "/timeout":
        response.writeHead(206).flushHeaders();
        break;
      default:
        response.writeHead(206).write(first);
    }
  });
  server.listen(8150, "127.0.0.1");
  await once(server, "listening");

  const button = (name) => page.getByRole("button", { name, exact: true });
  const events = (value) => page.getByText(value, { exact: true });

  try {
    await openPreview(page, button("Stream"), "/?app=ios&width=680&height=500");
    await button("Stream").click();
    await expect(events("headers")).toBeVisible();
    responses.get("/stream").write(first);

    // While these independent requests complete the delegate is still withholding disposition.
    await button("Buffered").click();
    await expect(events("Buffered requests passed")).toBeVisible();
    await expect(events("headers")).toBeVisible();

    await button("Allow response").click();
    await expect(events("headers | first bytes")).toBeVisible();
    responses.get("/stream").write(second);
    await expect(events("headers | first bytes | all bytes")).toBeVisible();
    responses.get("/stream").end();
    await expect(events("headers | first bytes | all bytes | done 0")).toBeVisible();

    await button("Reject").click();
    await expect(events("headers | done -999")).toBeVisible();
    await expect.poll(() => aborted.has("/reject")).toBe(true);

    await button("Cancel during body").click();
    await expect(events("headers | first bytes")).toBeVisible();
    await button("Cancel task").click();
    await expect(events("headers | first bytes | done -999")).toBeVisible();
    await expect.poll(() => aborted.has("/cancel")).toBe(true);

    await button("Cancel before resume").click();
    await expect(events("Cancellation queued")).toBeVisible();
    await button("Allow response").click();
    await expect(events("done -999")).toBeVisible();
    await button("Cancel task").click();
    await expect(events("done -999")).toBeVisible();

    await button("Empty").click();
    await expect(events("headers | done 0")).toBeVisible();

    await button("Denied").click();
    await expect(events("done -1008")).toBeVisible();

    await button("Timeout").click();
    await expect(events("headers")).toBeVisible();
    await expect(events("headers | done -1001")).toBeVisible();
    await expect.poll(() => aborted.has("/timeout")).toBe(true);
    await button("Allow response").click();
    await expect(events("headers | done -1001")).toBeVisible();
    expect(requests).toEqual([
      "/stream", "/buffered", "/buffered", "/reject", "/cancel", "/empty", "/denied", "/timeout",
    ]);
  } finally {
    server.closeAllConnections();
    await new Promise((resolve) => server.close(resolve));
  }
});

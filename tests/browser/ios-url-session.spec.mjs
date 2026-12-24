import { once } from "node:events";
import { createServer } from "node:http";
import { Readable, pipeline } from "node:stream";
import { expect, test } from "@playwright/test";
import { openPreview } from "./preview.mjs";

const binary = Buffer.from([0, 1, 255, 2]);

test("uses native-source URLSession APIs with browser fetch and completes each task once", async ({ page, context }, info) => {
  const xcode = process.platform === "darwin" && info.project.name.endsWith("-export");
  const apiPort = xcode ? 8124 : 8122;
  const requests = [];
  const aborted = [];
  const server = createServer(async (req, res) => {
    const { method, url, headers } = req;
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const body = Buffer.concat(chunks);
    requests.push({ method, url, headers, body });
    res.on("close", () => {
      if (!res.writableEnded) aborted.push(url);
    });
    res.setHeader("Access-Control-Allow-Origin", "*");
    res.setHeader("Access-Control-Expose-Headers", "X-Echo, X-Session");
    res.setHeader("Cache-Control", "no-store");

    if (method === "OPTIONS") {
      res.writeHead(204, {
        "Access-Control-Allow-Methods": "POST",
        "Access-Control-Allow-Headers": "content-type, x-echo, x-session",
      }).end();
      return;
    }
    switch (url) {
      case "/echo":
        res.writeHead(422, {
          "Content-Type": "application/octet-stream",
          "Content-Length": body.length,
          "X-Echo": headers["x-echo"] ?? "",
          "X-Session": headers["x-session"] ?? "",
        }).end(body);
        break;
      case "/redirect":
        res.writeHead(302, { Location: "/final" }).end();
        break;
      case "/final":
        res.writeHead(200, { "Content-Type": "text/plain; charset=UTF-8" }).end("final");
        break;
      case "/empty":
        res.writeHead(204).end();
        break;
      case "/oversized": {
        const chunk = Buffer.alloc(1024 * 1024);
        pipeline(Readable.from(Array(33).fill(chunk)), res, () => {});
        break;
      }
      case "/cors-denied":
        res.removeHeader("Access-Control-Allow-Origin");
        res.writeHead(200).end("blocked");
        break;
      case "/callback":
        res.writeHead(200, { "Content-Length": 6 }).end();
        break;
      case "/chunks": {
        let remaining = 8;
        res.writeHead(200).flushHeaders();
        const timer = setInterval(() => {
          res.write("A");
          remaining--;
          if (remaining === 0) res.end();
        }, 90);
        res.on("close", () => clearInterval(timer));
        break;
      }
      case "/idle": {
        res.writeHead(200).flushHeaders();
        const timer = setTimeout(() => res.end("done"), 750);
        res.on("close", () => clearTimeout(timer));
        break;
      }
      case "/cancel-running":
      case "/cancel-async":
        res.writeHead(200).flushHeaders();
        break;
      default:
        res.writeHead(404).end();
    }
  });
  server.listen(apiPort, "127.0.0.1");
  await once(server, "listening");

  const control = (name) => page.getByRole("button", { name, exact: true });
  try {
    if (xcode) {
      const response = await page.request.get("/pkg/ios/App.app/Info.plist");
      expect(response.ok()).toBe(true);
      const plist = await response.text();
      expect(plist).toContain(`http://127.0.0.1:${apiPort}`);
      expect(plist).not.toContain("excluded-from-browser");
    }
    await context.addCookies([{ name: "preview", value: "cookie", url: `http://127.0.0.1:${apiPort}/` }]);
    await openPreview(page, control("Run data requests"), "/?app=ios&width=420&height=500");
    await control("Run data requests").click();
    await expect(page.getByText("POST, redirect and empty response passed")).toBeVisible();
    const post = requests.find(({ method, url }) => method === "POST" && url === "/echo");
    expect(post?.body).toEqual(binary);
    expect(post.headers).toMatchObject({
      "content-type": "application/octet-stream",
      "x-echo": "first,second",
      "x-session": "configured",
    });
    expect(post.headers.cookie).toBeUndefined();
    expect(requests.some(({ method, url }) => method === "OPTIONS" && url === "/echo")).toBe(true);
    expect(requests.some(({ method, url }) => method === "GET" && url === "/final")).toBe(true);
    expect(requests.some(({ url }) => url === "/oversized-upload")).toBe(false);
    expect(requests.some(({ url }) => url === "/cors-denied")).toBe(true);

    await control("Run timeouts").click();
    await expect(page.getByText("Idle, override and resource timeouts passed")).toBeVisible();
    await expect.poll(() => aborted.filter((url) => url === "/chunks" || url === "/idle").sort())
      .toEqual(["/chunks", "/idle"]);

    await control("Prepare tasks").click();
    await expect(page.getByText("Completion results:", { exact: true })).toBeVisible();
    await control("Resume tasks").click();
    await expect(page.getByText("Completion results: success", { exact: true })).toBeVisible();
    await expect.poll(() => requests.filter(({ url }) => url.startsWith("/cancel")).map(({ url }) => url).sort())
      .toEqual(["/cancel-async", "/cancel-running"]);
    await control("Cancel tasks").click();
    await expect(page.getByText("Async task cancelled", { exact: true })).toBeVisible();
    const completed = page.getByText("Completion results: cancel-running, cancel-suspended, success", { exact: true });
    await expect(completed).toBeVisible();
    await expect.poll(() => aborted.filter((url) => url.startsWith("/cancel")).sort())
      .toEqual(["/cancel-async", "/cancel-running"]);
    await control("Resume tasks").click();
    await control("Cancel tasks").click();
    await expect(completed).toBeVisible();
    expect(requests.filter(({ url }) => url === "/callback").map(({ method }) => method)).toEqual(["HEAD"]);
    expect(requests.some(({ url }) => url === "/cancel-suspended")).toBe(false);
  } finally {
    server.closeAllConnections();
    await new Promise((resolve) => server.close(resolve));
  }
});

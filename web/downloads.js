const maxDownloadBytes = 32 * 1024 * 1024;
const success = 0;
const unavailable = 1;
const tooLarge = 2;
const unsupportedURL = 3;

async function download(address, signal) {
  let url;
  try {
    url = new URL(address, location.href);
  } catch {
    return { status: unsupportedURL };
  }
  if (url.protocol !== "http:" && url.protocol !== "https:") return { status: unsupportedURL };

  try {
    const response = await fetch(url, { signal });
    if (!response.ok || !response.body) return { status: unavailable };
    const reader = response.body.getReader();
    const chunks = [];
    let length = 0;
    try {
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        length += value.byteLength;
        if (length > maxDownloadBytes) {
          await reader.cancel();
          return { status: tooLarge };
        }
        chunks.push(value);
      }
    } finally {
      reader.releaseLock();
    }
    const bytes = new Uint8Array(length);
    let offset = 0;
    for (const chunk of chunks) {
      bytes.set(chunk, offset);
      offset += chunk.byteLength;
    }
    return { status: success, bytes };
  } catch {
    return { status: unavailable };
  }
}

export function createDownloads(onReady) {
  const active = new Map();
  const ready = new Map();

  return {
    sync(requests) {
      const ids = new Set(requests.map(({ id }) => id));
      const released = [];
      for (const [id, controller] of active) {
        if (ids.has(id)) continue;
        controller.abort();
        active.delete(id);
        ready.delete(id);
        released.push(id);
      }
      for (const request of requests) {
        const { id, url } = request;
        if (active.has(id)) continue;
        const controller = new AbortController();
        active.set(id, controller);
        download(url, controller.signal).then((result) => {
          if (controller.signal.aborted) return;
          ready.set(id, { request, result });
          onReady();
        });
      }
      return released;
    },
    flush(deliver) {
      for (const { request, result } of ready.values()) deliver(request, result);
      ready.clear();
    },
  };
}

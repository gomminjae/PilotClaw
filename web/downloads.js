const maxDownloadBytes = 32 * 1024 * 1024;
const maxTimerDelay = 2_147_483_647;

export const downloadStatus = {
  success: 0,
  unavailable: 1,
  tooLarge: 2,
  unsupportedURL: 3,
  timedOut: 4,
};

function decodeBody(body) {
  if (body === undefined) return;
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < bytes.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

async function download({ url: address, method, headers, body, requestTimeout, resourceTimeout, ephemeral },
  controller, successOnly, emit) {
  const { signal } = controller;
  let request;
  try {
    const url = successOnly ? new URL(address, location.href) : new URL(address);
    if (url.protocol !== "http:" && url.protocol !== "https:") return { status: downloadStatus.unsupportedURL };
    request = new Request(url, {
      method,
      headers,
      body: decodeBody(body),
      credentials: ephemeral ? "omit" : "same-origin",
      cache: ephemeral ? "no-store" : "default",
      mode: "cors",
      signal,
    });
  } catch {
    return { status: downloadStatus.unsupportedURL };
  }

  const start = performance.now();
  const idleDuration = requestTimeout === undefined ? Infinity : requestTimeout * 1_000;
  const resourceDeadline = resourceTimeout === undefined ? Infinity : start + resourceTimeout * 1_000;
  let idleDeadline = start + idleDuration;
  let timer;
  let timedOut = false;
  // Fetch reports response headers and body chunks. It exposes no upload progress here.
  const checkTimeout = () => {
    const remaining = Math.min(idleDeadline, resourceDeadline) - performance.now();
    if (remaining <= 0) {
      timedOut = true;
      controller.abort();
    } else if (Number.isFinite(remaining)) {
      timer = setTimeout(checkTimeout, Math.min(remaining, maxTimerDelay));
    }
  };

  const publish = async (event) => {
    // The guest controls when we read again. Only the resource timer runs while it handles an event.
    idleDeadline = Infinity;
    await emit(event);
    idleDeadline = performance.now() + idleDuration;
    clearTimeout(timer);
    checkTimeout();
    signal.throwIfAborted();
  };

  try {
    checkTimeout();
    const response = await fetch(request);
    idleDeadline = performance.now() + idleDuration;
    if (successOnly && (!response.ok || !response.body)) {
      controller.abort();
      return { status: downloadStatus.unavailable };
    }
    if (emit) await publish({ response });
    if (!response.body) return { status: downloadStatus.success, response, bytes: new Uint8Array() };

    const reader = response.body.getReader();
    const chunks = [];
    let length = 0;
    try {
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        idleDeadline = performance.now() + idleDuration;
        length += value.byteLength;
        if (length > maxDownloadBytes) {
          controller.abort();
          return { status: downloadStatus.tooLarge };
        }
        if (emit) await publish({ bytes: value });
        else chunks.push(value);
      }
    } finally {
      reader.releaseLock();
    }
    if (emit) return { status: downloadStatus.success };
    const bytes = new Uint8Array(length);
    let offset = 0;
    for (const chunk of chunks) {
      bytes.set(chunk, offset);
      offset += chunk.byteLength;
    }
    return { status: downloadStatus.success, response, bytes };
  } catch {
    return { status: timedOut ? downloadStatus.timedOut : downloadStatus.unavailable };
  } finally {
    clearTimeout(timer);
  }
}

export function createDownloads(onReady) {
  const active = new Map();
  const ready = new Map();

  function enqueue(entry, event) {
    let events = ready.get(entry.id);
    if (!events) ready.set(entry.id, events = []);
    events.push({ entry, event });
    onReady();
  }

  return {
    sync(requests) {
      const ids = new Set(requests.map(({ id }) => id));
      const released = [];
      for (const [id, { controller }] of active) {
        if (ids.has(id)) continue;
        controller.abort();
        active.delete(id);
        ready.delete(id);
        released.push(id);
      }
      for (const entry of requests) {
        const { id, request = entry, successOnly = true, streamsBody = false } = entry;
        if (active.has(id)) continue;
        const controller = new AbortController();
        const { signal } = controller;
        const downloadState = { controller, sequence: 0, acknowledge: undefined };
        active.set(id, downloadState);
        const emit = streamsBody ? (event) => {
          signal.throwIfAborted();
          const sequence = ++downloadState.sequence;
          return new Promise((resolve) => {
            const resume = () => {
              signal.removeEventListener("abort", resume);
              downloadState.acknowledge = undefined;
              resolve();
            };
            downloadState.acknowledge = resume;
            signal.addEventListener("abort", resume, { once: true });
            enqueue(entry, { ...event, sequence });
          });
        } : undefined;
        download(request, controller, successOnly, emit).then((result) => {
          if (active.get(id) === downloadState) enqueue(entry, result);
        });
      }
      return released;
    },
    acknowledge(id, sequence) {
      const state = active.get(id >>> 0);
      if (state?.sequence === (sequence >>> 0)) state.acknowledge?.();
    },
    flush(deliver) {
      for (const events of ready.values()) {
        for (const { entry, event } of events) deliver(entry, event);
      }
      ready.clear();
    },
  };
}

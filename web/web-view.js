// This code runs inside a sandboxed iframe with its own opaque origin.
function documentBridge(channel, nonce, applyScrollPosition) {
  const notify = (kind, fields = {}) => parent.postMessage({ channel, kind, ...fields }, "*");
  let initialized = false;
  let handlers = {};
  let scrollEnabled = true;
  let scrollRevision;
  let scrollingToOffset = false;
  let reportedOffset;
  let savedOverflow;

  window.pilotclawContentWorld = (world) => new Proxy(window, {
    get(target, property) {
      if (property === "webkit") {
        return { messageHandlers: Object.fromEntries((handlers[world] ?? []).map((name) => [
          name, { postMessage: (body) => notify("message", { world, name, body: JSON.stringify(body) }) },
        ])) };
      }
      const value = Reflect.get(target, property, target);
      return typeof value === "function" ? value.bind(target) : value;
    },
  });
  window.pilotclawCallResult = (callID, value, error) => {
    notify("result", { callID, body: JSON.stringify(value), error });
  };

  const run = (source, world) => {
    const script = document.createElement("script");
    script.nonce = nonce;
    script.textContent = `(function(window) {\n${source}\n})(window.pilotclawContentWorld(${JSON.stringify(world)}));`;
    document.head.append(script);
    script.remove();
  };
  const setScrollEnabled = (enabled) => {
    if (enabled === scrollEnabled) return;
    scrollEnabled = enabled;
    const style = document.documentElement.style;
    if (enabled) {
      for (const [name, value, priority] of savedOverflow) style.setProperty(name, value, priority);
    } else {
      savedOverflow = ["overflow-x", "overflow-y"].map((name) =>
        [name, style.getPropertyValue(name), style.getPropertyPriority(name)]);
      style.setProperty("overflow", "hidden", "important");
    }
  };
  const reportScroll = (programmatic, finished) => {
    if (scrollRevision === undefined || (!scrollEnabled && !programmatic)) return;
    const x = scrollX;
    const y = scrollY;
    if (!(programmatic && finished) && reportedOffset?.x === x && reportedOffset.y === y) return;
    reportedOffset = { x, y };
    notify("scroll", { scroll: { revision: scrollRevision, x, y, programmatic, finished } });
  };
  const setScrollPosition = (position) => {
    scrollRevision = position.revision;
    scrollingToOffset = applyScrollPosition(document.scrollingElement, position);
    if (!scrollingToOffset) reportScroll(true, true);
  };
  addEventListener("scroll", () => reportScroll(scrollingToOffset, !scrollingToOffset));
  addEventListener("scrollend", () => {
    if (!scrollingToOffset) return;
    scrollingToOffset = false;
    reportScroll(true, true);
  });
  addEventListener("message", ({ source, data }) => {
    if (source !== parent || data?.channel !== channel) return;
    if (data.kind === "initialize" && !initialized) {
      initialized = true;
      handlers = data.handlers;
      setScrollEnabled(data.scrollEnabled);
      for (const script of data.scripts) run(script.source, script.world);
      notify("ready");
    } else if (data.kind === "scroll" && initialized) {
      setScrollEnabled(data.enabled);
      if (data.position) setScrollPosition(data.position);
    } else if (data.kind === "call" && initialized) {
      const request = data.call;
      const args = JSON.parse(request.arguments);
      const names = Object.keys(args);
      if (names.some((name) => !/^[A-Za-z_$][\w$]*$/.test(name))) {
        notify("result", { callID: request.id, error: "Invalid JavaScript argument name." });
        return;
      }
      run(`
        (async function(${names.join(",")}) {\n${request.source}\n})(...${JSON.stringify(Object.values(args))})
          .then(value => window.pilotclawCallResult(${request.id}, value))
          .catch(error => window.pilotclawCallResult(${request.id}, null, String(error)));
      `, request.world);
    }
  });
  document.addEventListener("click", (event) => {
    const href = event.target.closest?.("a[href]")?.getAttribute("href");
    if (!href || href.startsWith("#")) return;
    event.preventDefault();
    try {
      const base = document.querySelector("base")?.href;
      const link = base ? new URL(href, base) : new URL(href);
      if (["http:", "https:", "mailto:", "tel:"].includes(link.protocol)) notify("link", { body: link.href });
    } catch {
      // A relative link without a base URL has no destination.
    }
  }, true);
  addEventListener("wheel", (event) => {
    if (scrollEnabled) return;
    event.preventDefault();
    const scale = (pageSize) => event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? pageSize : 1;
    notify("wheel", { x: event.deltaX * scale(innerWidth), y: event.deltaY * scale(innerHeight) });
  }, { passive: false });
  const reportViewport = () => notify("viewport", { width: innerWidth });
  addEventListener("resize", reportViewport);
  document.addEventListener("DOMContentLoaded", () => {
    reportViewport();
    notify("boot");
    // Chromium can apply the isolated frame's emulated viewport after DOMContentLoaded.
    requestAnimationFrame(reportViewport);
  }, { once: true });
}

function documentHTML(spec, channel, applyScrollPosition) {
  const doc = new DOMParser().parseFromString(spec.html, "text/html");
  doc.querySelectorAll("script, iframe, frame, object, embed, base, meta[http-equiv]").forEach((node) => node.remove());
  if (spec.baseURL) {
    const baseURL = new URL(spec.baseURL);
    if (["http:", "https:"].includes(baseURL.protocol)) {
      const base = doc.createElement("base");
      base.href = baseURL.href;
      doc.head.prepend(base);
    }
  }
  const nonce = crypto.randomUUID();
  const csp = doc.createElement("meta");
  csp.httpEquiv = "Content-Security-Policy";
  csp.content = `default-src 'none'; script-src 'nonce-${nonce}'; style-src 'unsafe-inline' https: http:; `
    + "img-src data: https: http:; font-src data: https: http:; base-uri https: http:; form-action 'none'";
  const bootstrap = doc.createElement("script");
  bootstrap.setAttribute("nonce", nonce);
  bootstrap.textContent = `(${documentBridge})(${JSON.stringify(channel)}, ${JSON.stringify(nonce)}, (${applyScrollPosition}))`;
  doc.head.prepend(csp, bootstrap);
  return `<!doctype html>${doc.documentElement.outerHTML}`;
}

export function createWebViews({ onEvent, setBounds, scale, scroll, applyScrollPosition }) {
  const active = new Map();
  const post = (entry, kind, fields) => {
    entry.iframe.contentWindow.postMessage({ channel: entry.channel, kind, ...fields }, "*");
  };
  const resize = (entry) => {
    entry.iframe.style.width = `${entry.width * entry.viewportScale}px`;
    entry.iframe.style.height = `${entry.height * entry.viewportScale}px`;
    entry.iframe.style.transform = `scale(${scale()})`;
  };
  const sendCalls = (entry) => {
    for (const call of entry.document.calls) {
      if (call.id <= entry.lastCall) continue;
      entry.lastCall = call.id;
      post(entry, "call", { call });
    }
  };
  const syncScroll = (entry, previous) => {
    const { scrollEnabled, scrollPosition } = entry.document;
    const position = previous?.scrollPosition.revision !== scrollPosition.revision ? scrollPosition : undefined;
    if (position || previous?.scrollEnabled !== scrollEnabled) {
      post(entry, "scroll", { enabled: scrollEnabled, position });
    }
  };
  addEventListener("message", ({ source, origin, data }) => {
    if (origin !== "null" || typeof data?.channel !== "string") return;
    const entry = [...active.values()].find((view) =>
      view.channel === data.channel && view.iframe.contentWindow === source);
    if (!entry) return;
    if (data.kind === "boot") {
      const { handlers, scripts, scrollEnabled } = entry.document;
      post(entry, "initialize", { handlers, scripts, scrollEnabled });
    } else if (data.kind === "viewport" && Number.isFinite(data.width) && data.width > 0) {
      const outer = entry.iframe.clientWidth;
      const density = window.devicePixelRatio;
      // Chrome's viewport emulation can size the isolated frame in device pixels.
      if (Math.abs(outer - data.width) <= 1) entry.viewportScale = 1;
      else if (Math.abs(outer - data.width * density) <= density) entry.viewportScale = density;
      resize(entry);
    } else if (data.kind === "wheel" && !entry.document.scrollEnabled && Number.isFinite(data.x) && Number.isFinite(data.y)) {
      scroll(entry.scrollIndex, data.x, data.y);
    } else if (["ready", "message", "link", "result", "scroll"].includes(data.kind)) {
      const current = () => active.get(entry.id) === entry && entry.channel === data.channel;
      if (data.kind === "ready") {
        if (entry.ready) return;
        entry.ready = true;
        syncScroll(entry);
        sendCalls(entry);
      }
      if (data.kind === "scroll") {
        const offset = data.scroll;
        if (!entry.ready || !Number.isFinite(offset?.x) || !Number.isFinite(offset.y)
            || typeof offset.programmatic !== "boolean" || typeof offset.finished !== "boolean") return;
        onEvent(entry.id, { kind: "scroll", scroll: offset, generation: entry.document.generation }, () =>
          current() && offset.revision === entry.document.scrollPosition.revision
          && (entry.document.scrollEnabled || offset.programmatic));
      } else {
        onEvent(entry.id, { ...data, generation: entry.document.generation }, current);
      }
    }
  });

  return (nodes, layerFor) => {
    const visible = nodes.filter((node) => node.webView);
    const ids = new Set(visible.map((node) => node.id));
    for (const [id, entry] of active) {
      if (ids.has(id)) continue;
      entry.element.remove();
      active.delete(id);
    }
    for (const node of visible) {
      const layer = layerFor(node);
      let entry = active.get(node.id);
      if (!entry) {
        const element = document.createElement("div");
        element.className = "web-view";
        const iframe = document.createElement("iframe");
        iframe.title = "Embedded web content";
        iframe.setAttribute("sandbox", "allow-scripts");
        iframe.referrerPolicy = "no-referrer";
        element.append(iframe);
        entry = { id: node.id, element, iframe, viewportScale: 1 };
        active.set(node.id, entry);
      }
      const previous = entry.document;
      entry.document = node.webView;
      entry.scrollIndex = node.scrollIndex;
      const moved = entry.element.parentElement !== layer.element;
      if (moved) layer.element.append(entry.element);
      setBounds(entry.element, node.bounds, layer);
      entry.width = node.bounds.right - node.bounds.left;
      entry.height = node.bounds.bottom - node.bounds.top;
      resize(entry);
      entry.element.toggleAttribute("inert", node.accessibilityHidden === true);
      entry.element.style.pointerEvents = node.hitTestingDisabled ? "none" : "";
      entry.element.style.opacity = node.overlayOpacity ?? "";
      if (moved || previous?.generation !== node.webView.generation) {
        entry.channel = crypto.randomUUID();
        entry.ready = false;
        entry.lastCall = 0;
        entry.iframe.srcdoc = documentHTML(node.webView, entry.channel, applyScrollPosition);
      } else if (entry.ready) {
        syncScroll(entry, previous);
        sendCalls(entry);
      }
    }
  };
}

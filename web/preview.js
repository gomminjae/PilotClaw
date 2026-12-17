import { createWebViews } from "./web-view.js";
import { installGestures } from "./drag-gesture.js";

const canvas = document.querySelector("#preview");
const status = document.querySelector("#status");
const controls = document.querySelector("#app-controls");
const controlLayer = document.querySelector("#control-layer");
const device = document.querySelector("#device");

function showError(error) {
  console.error(error);
  status.textContent = `Preview failed: ${error.message ?? error}`;
  status.hidden = false;
}

export function startPreview(loadApp, { embedded = false } = {}) {
  start(loadApp, embedded).catch(showError);
}

async function start(loadApp, embedded) {
  if (!navigator.gpu) {
    throw new Error("This preview needs a browser with WebGPU enabled.");
  }

  const query = new URLSearchParams(location.search);
  for (const dimension of ["width", "height"]) {
    if (!query.has(dimension)) continue;
    const size = Number(query.get(dimension));
    if (!Number.isInteger(size) || size < 1 || size > 65535) {
      throw new Error(`Preview ${dimension} must be a positive integer between 1 and 65535.`);
    }
    canvas[dimension] = size;
  }
  const { width, height } = canvas;
  canvas.dataset.logicalWidth = width;
  canvas.dataset.logicalHeight = height;
  canvas.style.aspectRatio = `${width} / ${height}`;
  document.documentElement.style.setProperty("--preview-width", `${width}px`);

  const { default: init, BrowserEngine } = await import("./pkg/pilotclaw_engine.js");
  await init();
  let engine;
  try {
    engine = await BrowserEngine.create(canvas, window.devicePixelRatio);
  } catch (cause) {
    throw new Error("This preview needs a usable WebGPU device. Check that WebGPU is enabled in your browser.", { cause });
  }
  const app = await loadApp(width, height, engine);
  const activeControls = new Map();
  const scrollViewport = document.createElement("div");
  scrollViewport.id = "scroll-viewport";
  scrollViewport.hidden = true;
  const scrollLayer = document.createElement("div");
  scrollViewport.append(scrollLayer);
  controls.append(scrollViewport);
  const scroll = () => {
    const displayHeight = canvas.getBoundingClientRect().height;
    if (displayHeight) engine.setScrollOffset(scrollViewport.scrollTop * height / displayHeight);
  };
  const pageState = new Map();
  let currentPage;
  let pending = Promise.resolve();
  const fixed = { element: controlLayer, left: 0, top: 0, width, height };
  let scrolling;
  let frameRequest;
  let inspected = [];
  const syncWebViews = createWebViews({
    onEvent: (id, event) => act(() => app.webEvent(id, event)),
    setBounds,
    scale: () => canvas.getBoundingClientRect().width / width,
    scroll: (pixels) => { scrollViewport.scrollTop += pixels; },
  });
  const animate = () => {
    frameRequest = undefined;
    try {
      const follows = engine.advanceAnimation(performance.now());
      inspected = JSON.parse(engine.inspect());
      syncWebViews(inspected, fixed, scrolling);
      for (const node of inspected) {
        const entry = activeControls.get(node.id);
        if (entry && node.role !== "text") {
          setBounds(entry.input, node.bounds, node.scrolls ? scrolling : fixed);
        }
      }
      if (follows) frameRequest = requestAnimationFrame(animate);
    } catch (error) {
      showError(error);
    }
  };
  const act = (action, id) => {
    pending = pending.then(async () => {
      if (app.tree && id !== undefined) {
        const control = activeControls.get(id);
        if (!control || control.input.disabled) return;
      }
      try {
        const frame = await action();
        if (frame) render(frame);
      } catch (error) {
        showError(error);
      }
    });
  };
  const render = ({ scene, tree, message, navigationPages = [], animation, didRender }) => {
    if (tree) {
      const nextPage = navigationPages.at(-1);
      const pageChanged = currentPage !== nextPage;
      const scale = canvas.getBoundingClientRect().height / height || 1;
      const focusedControl = pageChanged
        ? [...activeControls].find(([, entry]) => entry.input === document.activeElement)?.[0]
        : undefined;
      if (pageChanged && currentPage !== undefined) {
        pageState.set(currentPage, { scroll: scrollViewport.scrollTop / scale, focus: focusedControl });
      }
      const motion = engine.setTree(
        JSON.stringify(tree), animation && JSON.stringify(animation), performance.now(), pageChanged,
      );
      device.toggleAttribute("data-drag-gestures", engine.hasGestureRegions());
      device.toggleAttribute("data-multitouch-gestures", engine.hasMultitouchRegions());
      const viewport = JSON.parse(engine.scrollViewport());
      scrolling = undefined;
      scrollViewport.hidden = !viewport;
      if (viewport) {
        const { left, top, right, bottom } = viewport.bounds;
        const width = right - left;
        const height = bottom - top;
        setBounds(scrollViewport, viewport.bounds, fixed);
        scrollViewport.toggleAttribute("data-scrollable", viewport.contentHeight > height);
        scrollLayer.style.height = `${100 * viewport.contentHeight / height}%`;
        scrolling = { element: scrollLayer, left, top, width, height: viewport.contentHeight };
      } else {
        scrollViewport.scrollTop = 0;
      }
      inspected = JSON.parse(engine.inspect());
      syncControls(inspected.filter((node) => !node.webView), activeControls, app, act, fixed, scrolling);
      syncWebViews(inspected, fixed, scrolling);
      if (pageChanged) {
        const saved = pageState.get(nextPage);
        scrollViewport.scrollTop = (saved?.scroll ?? 0) * scale;
        if (focusedControl !== undefined) {
          const savedControl = activeControls.get(saved?.focus);
          const target = savedControl && !savedControl.accessibilityHidden
            ? savedControl
            : [...activeControls.values()].find((entry) =>
              entry.role === "button" && !entry.accessibilityHidden && !entry.input.disabled);
          target?.input.focus({ preventScroll: true });
        }
        currentPage = nextPage;
        const retained = new Set(navigationPages);
        for (const page of pageState.keys()) {
          if (!retained.has(page)) pageState.delete(page);
        }
      }
      scroll();
      if (motion && frameRequest === undefined) {
        frameRequest = requestAnimationFrame(animate);
      } else if (!motion && frameRequest !== undefined) {
        cancelAnimationFrame(frameRequest);
        frameRequest = undefined;
      }
    } else {
      engine.setScene(scene);
    }
    if (status.textContent !== message) status.textContent = message;
    if (embedded) status.hidden = true;
    didRender?.();
  };
  render(app);
  if (app.gesture) {
    installGestures(device, canvas, width, height,
      (x, y) => JSON.parse(engine.gestureRegions(x, y)),
      (id, value) => act(() => app.gesture(id, value)));
  }
  app.onUpdate?.(act);
  const updateDisplayScale = () => {
    const scale = window.devicePixelRatio;
    matchMedia(`(resolution: ${scale}dppx)`).addEventListener("change", updateDisplayScale, { once: true });
    try {
      engine.setDisplayScale(scale);
      app.onDisplayScaleChange?.();
    } catch (error) {
      showError(error);
    }
  };
  updateDisplayScale();
  device.hidden = false;

  const reportHit = (x, y) => {
    const id = engine.hitTest(x, y);
    if (!app.tap) {
      status.textContent = id === undefined ? "No node hit." : `Node ${id} hit.`;
    } else if (id !== undefined) {
      const control = activeControls.get(id);
      if (control?.role === "textField") control.input.focus();
      else act(() => app.tap(id), id);
    }
  };

  canvas.addEventListener("click", (event) => {
    const bounds = canvas.getBoundingClientRect();
    const x = (event.clientX - bounds.left) * width / bounds.width;
    const y = (event.clientY - bounds.top) * height / bounds.height;
    reportHit(x, y);
  });

  if (app.tree) {
    canvas.setAttribute("aria-hidden", "true");
    controls.hidden = false;
    const updateScroll = () => {
      try {
        scroll();
      } catch (error) {
        showError(error);
      }
    };
    scrollViewport.addEventListener("scroll", updateScroll);
    new ResizeObserver(() => {
      updateScroll();
      syncWebViews(inspected, fixed, scrolling);
    }).observe(controls);
    document.querySelectorAll("button[data-x][data-y]").forEach((button) => { button.hidden = true; });
  } else if (app.tap) {
    canvas.setAttribute("aria-label", "Swift counter preview");
    document.querySelector("[data-fixture-only]").hidden = true;
    const button = document.querySelector("[data-counter-label]");
    button.textContent = button.dataset.counterLabel;
  }

  for (const button of document.querySelectorAll("button[data-x][data-y]")) {
    button.disabled = false;
    button.addEventListener("click", () => reportHit(Number(button.dataset.x), Number(button.dataset.y)));
  }
}

function setBounds(element, bounds, layer) {
  const { left, top, right, bottom } = bounds;
  element.style.left = `${100 * (left - layer.left) / layer.width}%`;
  element.style.width = `${100 * (right - left) / layer.width}%`;
  element.style.top = `${100 * (top - layer.top) / layer.height}%`;
  element.style.height = `${100 * (bottom - top) / layer.height}%`;
}

function syncControls(nodes, active, app, act, fixed, scrolling) {
  const present = new Set(nodes.map((node) => node.id));
  for (const [id, entry] of active) {
    if (present.has(id)) continue;
    entry.input.remove();
    active.delete(id);
  }
  const positions = new Map();
  for (const node of nodes) {
    let entry = active.get(node.id);
    if (!entry) {
      const field = node.role === "textField";
      const text = node.role === "text";
      const input = document.createElement(field ? "input" : text ? "span" : "button");
      if (field) {
        input.type = "text";
        input.maxLength = 16384;
        const edit = () => {
          const value = input.value;
          const current = active.get(node.id);
          if (!current || value === current.value) return;
          current.value = value;
          act(() => app.edit(node.id, value), node.id);
        };
        input.addEventListener("input", (event) => { if (!event.isComposing) edit(); });
        input.addEventListener("compositionend", edit);
      } else if (text) {
        input.className = "label";
      } else {
        input.type = "button";
        if (node.role === "toggle") input.setAttribute("role", "switch");
        input.addEventListener("mousedown", (event) => {
          if (entry.accessibilityHidden) event.preventDefault();
        });
        input.addEventListener("click", () => act(() => app.tap(node.id), node.id));
      }
      entry = { role: node.role, input };
      active.set(node.id, entry);
    }
    const { input } = entry;
    const hidden = node.accessibilityHidden === true;
    if (hidden && !entry.accessibilityHidden && input === document.activeElement) input.blur();
    entry.accessibilityHidden = hidden;
    if (entry.accessibilityHidden) input.setAttribute("aria-hidden", "true");
    else input.removeAttribute("aria-hidden");
    const layer = node.scrolls ? scrolling : fixed;
    if (node.role !== "text") {
      setBounds(input, node.bounds, layer);
      input.disabled = !node.enabled;
      input.style.pointerEvents = node.hitTestingDisabled ? "none" : "";
      if (entry.accessibilityHidden) input.tabIndex = -1;
      else input.removeAttribute("tabindex");
    }
    if (node.role === "toggle") input.setAttribute("aria-checked", String(node.checked));
    if (node.role === "textField") {
      input.setAttribute("aria-label", node.accessibilityLabel ?? node.label);
      input.placeholder = node.label;
      const ink = node.foreground;
      input.style.setProperty("--input-ink", ink ? `rgb(${ink[0]} ${ink[1]} ${ink[2]} / ${ink[3] / 255})` : "");
      entry.value = node.value;
      if (input.value !== node.value) input.value = node.value;
    } else {
      input.textContent = node.label;
      if (node.accessibilityLabel) input.setAttribute("aria-label", node.accessibilityLabel);
      else input.removeAttribute("aria-label");
    }
    const position = positions.has(layer) ? positions.get(layer) : layer.element.firstElementChild;
    if (input !== position) layer.element.insertBefore(input, position);
    positions.set(layer, input.nextElementSibling);
  }
}

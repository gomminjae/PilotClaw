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
  const containerSafeArea = query.get("safeArea");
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
  if (containerSafeArea !== null) {
    const values = containerSafeArea.split(",");
    if (values.length !== 4 || values.some((value) =>
      value.trim() === "" || !Number.isFinite(Number(value)) || Number(value) < 0)) {
      throw new Error("Preview safeArea must contain four nonnegative numbers in top,leading,bottom,trailing order.");
    }
    const [top, leading, bottom, trailing] = values.map(Number);
    if (leading + trailing > width || top + bottom > height) {
      throw new Error("Preview safeArea exceeds the viewport.");
    }
    engine.setSafeArea(JSON.stringify({
      container: { top, leading, bottom, trailing },
      keyboard: { top: 0, leading: 0, bottom: 0, trailing: 0 },
    }));
  }
  const app = await loadApp(width, height, engine);
  const activeControls = new Map();
  const viewports = new Map();
  let scrolling = [];
  const scrollScale = () => canvas.getBoundingClientRect().width / width;
  const readScroll = (scale = scrollScale() || 1) => scrolling.map(({ viewport, maxX, maxY }) => ({
    x: Math.min(maxX, Math.max(0, viewport.scrollLeft / scale)),
    y: Math.min(maxY, Math.max(0, viewport.scrollTop / scale)),
  }));
  const scroll = () => {
    const scale = scrollScale();
    if (!scale || controls.hidden) return;
    for (const entry of scrolling) {
      const { position, viewport } = entry;
      if (!position || entry.appliedRevision === position.revision) continue;
      viewport.scrollLeft = position.x * scale;
      viewport.scrollTop = position.y * scale;
      entry.appliedRevision = position.revision;
      entry.reportedOffset = undefined;
    }
    const offsets = readScroll(scale);
    if (engine.setScrollOffsets(JSON.stringify(offsets))) app.onScrollGeometryChange?.();
    for (const [index, entry] of scrolling.entries()) {
      if (!entry.position) continue;
      const offset = offsets[index];
      if (entry.reportedOffset?.x === offset.x && entry.reportedOffset.y === offset.y) continue;
      app.recordScroll?.(entry.id, entry.appliedRevision, offset.x, offset.y);
      entry.reportedOffset = offset;
    }
  };
  const layerFor = (node) => scrolling[node.scrollIndex]?.layer ?? fixed;
  const scrollWebView = (index, x, y) => {
    while (index != null && (x || y)) {
      const { viewport, parent } = scrolling[index];
      const { scrollLeft, scrollTop } = viewport;
      if (viewport.hasAttribute("data-scroll-x")) viewport.scrollLeft += x;
      if (viewport.hasAttribute("data-scroll-y")) viewport.scrollTop += y;
      x -= viewport.scrollLeft - scrollLeft;
      y -= viewport.scrollTop - scrollTop;
      index = parent;
    }
  };
  const pageState = new Map();
  let currentPage;
  let pending = Promise.resolve();
  const fixed = { element: controlLayer, left: 0, top: 0, width, height };
  let frameRequest;
  let inspected = [];
  const syncWebViews = createWebViews({
    onEvent: (id, event) => act(() => app.webEvent(id, event)),
    setBounds,
    scale: () => canvas.getBoundingClientRect().width / width,
    scroll: scrollWebView,
  });
  const animate = () => {
    frameRequest = undefined;
    try {
      const follows = engine.advanceAnimation(performance.now());
      inspected = JSON.parse(engine.inspect());
      syncWebViews(inspected, layerFor);
      for (const node of inspected) {
        const entry = activeControls.get(node.id);
        if (entry && node.role !== "text") {
          setBounds(entry.input, node.bounds, layerFor(node));
          if (node.role === "textField") entry.input.style.opacity = node.overlayOpacity ?? "";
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
      const scale = scrollScale() || 1;
      const focusedControl = pageChanged
        ? [...activeControls].find(([, entry]) => entry.input === document.activeElement)?.[0]
        : undefined;
      if (pageChanged && currentPage !== undefined) {
        const offsets = readScroll();
        const positions = new Map(scrolling.map(({ id, appliedRevision }, index) =>
          [id, { ...offsets[index], revision: appliedRevision }]));
        pageState.set(currentPage, { positions, focus: focusedControl });
      }
      const motion = engine.setTree(
        JSON.stringify(tree), animation && JSON.stringify(animation), performance.now(), pageChanged,
      );
      device.toggleAttribute("data-drag-gestures", engine.hasGestureRegions());
      device.toggleAttribute("data-multitouch-gestures", engine.hasMultitouchRegions());
      scrolling = syncScrollViewports(JSON.parse(engine.scrollViewports()), viewports, fixed, controls);
      inspected = JSON.parse(engine.inspect());
      syncControls(inspected.filter((node) => !node.webView), activeControls, app, act, layerFor);
      syncWebViews(inspected, layerFor);
      if (pageChanged) {
        const saved = pageState.get(nextPage);
        for (const entry of scrolling) {
          const { id, viewport, position } = entry;
          const offset = saved?.positions.get(id);
          if (position && offset?.revision !== position.revision) {
            entry.appliedRevision = undefined;
            continue;
          }
          viewport.scrollLeft = (offset?.x ?? 0) * scale;
          viewport.scrollTop = (offset?.y ?? 0) * scale;
          entry.appliedRevision = position?.revision;
          entry.reportedOffset = undefined;
        }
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
      (x, y) => {
        scroll();
        return JSON.parse(engine.gestureRegions(x, y));
      },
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
    if (app.tree) scroll();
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
    controls.addEventListener("scroll", updateScroll, true);
    updateScroll();
    new ResizeObserver(() => {
      updateScroll();
      syncWebViews(inspected, layerFor);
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

function syncScrollViewports(specs, active, fixed, controls) {
  const ids = new Set(specs.map(({ id }) => id));
  const ordered = [];
  for (const spec of specs) {
    const { id, parent, bounds, axis, contentWidth, contentHeight } = spec;
    let entry = active.get(id);
    if (!entry) {
      const viewport = document.createElement("div");
      viewport.className = "scroll-viewport";
      const content = document.createElement("div");
      content.className = "scroll-content";
      const overlay = document.createElement("div");
      overlay.className = "scroll-overlay";
      viewport.append(content);
      content.append(overlay);
      entry = { id, viewport, content, layer: { element: overlay } };
      active.set(id, entry);
    }
    const ancestor = ordered[parent];
    const mount = ancestor?.content ?? controls;
    const upperLayer = ancestor?.layer ?? fixed;
    const { viewport, content, layer } = entry;
    if (viewport.parentElement !== mount) mount.insertBefore(viewport, upperLayer.element);
    viewport.id = ordered.length === 0 ? "scroll-viewport" : "";
    viewport.dataset.axis = axis;
    const { left, top, right, bottom } = bounds;
    const width = right - left;
    const height = bottom - top;
    setBounds(viewport, bounds, upperLayer);
    viewport.toggleAttribute("data-scroll-x", contentWidth > width);
    viewport.toggleAttribute("data-scroll-y", contentHeight > height);
    viewport.style.pointerEvents = spec.hitTestingDisabled ? "none" : "";
    content.style.width = `${100 * contentWidth / width}%`;
    content.style.height = `${100 * contentHeight / height}%`;
    Object.assign(layer, { left, top, width: contentWidth, height: contentHeight });
    entry.parent = parent;
    entry.maxX = Math.max(0, contentWidth - width);
    entry.maxY = Math.max(0, contentHeight - height);
    entry.position = spec.position;
    ordered.push(entry);
  }
  for (const [id, entry] of active) {
    if (ids.has(id)) continue;
    entry.viewport.remove();
    active.delete(id);
  }
  return ordered;
}

function syncControls(nodes, active, app, act, layerFor) {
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
    const layer = layerFor(node);
    if (node.role !== "text") {
      setBounds(input, node.bounds, layer);
      input.disabled = !node.enabled;
      input.style.pointerEvents = node.hitTestingDisabled ? "none" : "";
      if (entry.accessibilityHidden) input.tabIndex = -1;
      else input.removeAttribute("tabindex");
    }
    if (node.role === "toggle") input.setAttribute("aria-checked", String(node.checked));
    if (node.role === "textField") {
      input.style.opacity = node.overlayOpacity ?? "";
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

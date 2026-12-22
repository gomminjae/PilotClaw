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
  const inputFocus = new WeakMap();
  const viewports = new Map();
  let scrolling = [];
  const scrollScale = () => canvas.getBoundingClientRect().width / width;
  const readScroll = (scale = scrollScale() || 1) => scrolling.map(({ viewport, maxX, maxY }) => ({
    x: Math.min(maxX, Math.max(0, viewport.scrollLeft / scale)),
    y: Math.min(maxY, Math.max(0, viewport.scrollTop / scale)),
  }));
  const scroll = (finishedViewport) => {
    const scale = scrollScale();
    if (!scale || controls.hidden) return;
    for (const entry of scrolling) {
      const { position, viewport } = entry;
      const animationFinished = entry.animating && viewport === finishedViewport;
      if (animationFinished) entry.animating = false;
      if (!position) continue;
      if (entry.appliedRevision === position.revision) {
        if (viewport === finishedViewport) {
          if (entry.scrollEnabled && !entry.skipSnap && !animationFinished) {
            snapScrollPosition(viewport, position.snapInterval, scale);
          }
          entry.skipSnap = false;
        }
        if (!entry.scrollEnabled && !entry.animating && !animationFinished) {
          // A focused descendant can move an overflow:hidden viewport. Keep the last accepted offset.
          const { x, y } = entry.reportedOffset ?? position;
          const left = Math.min(entry.maxX, Math.max(0, x)) * scale;
          const top = Math.min(entry.maxY, Math.max(0, y)) * scale;
          if (Math.abs(viewport.scrollLeft - left) >= 1 || Math.abs(viewport.scrollTop - top) >= 1) {
            viewport.scrollTo({ left, top, behavior: "instant" });
          }
        }
        continue;
      }
      const { scrollLeft, scrollTop } = viewport;
      entry.animating = applyScrollPosition(viewport, position, scale);
      entry.skipSnap = entry.animating || scrollLeft !== viewport.scrollLeft || scrollTop !== viewport.scrollTop;
      entry.appliedRevision = position.revision;
      entry.reportedOffset = undefined;
    }
    const offsets = readScroll(scale);
    if (engine.setScrollOffsets(JSON.stringify(offsets))) app.onScrollGeometryChange?.();
    for (const [index, entry] of scrolling.entries()) {
      entry.viewport.toggleAttribute("data-pull-at-top", entry.canRefresh && entry.viewport.scrollTop <= 0);
      if (!entry.position) continue;
      const offset = offsets[index];
      const finished = !entry.animating;
      const last = entry.reportedOffset;
      if (last?.x === offset.x && last.y === offset.y && last.finished === finished) continue;
      entry.reportedOffset = { ...offset, finished };
      const revision = entry.appliedRevision;
      act(() => {
        if (viewports.get(entry.id) !== entry || entry.appliedRevision !== revision) return;
        return app.recordScroll?.(entry.id, revision, offset.x, offset.y, finished);
      });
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
  let overlay;
  const presentation = document.createElement("div");
  presentation.className = "presentation-accessibility";
  presentation.tabIndex = -1;
  presentation.hidden = true;
  controls.append(presentation);
  const overlayFocusTargets = () => inspected.map((node) => activeControls.get(node.id)).filter((entry) =>
    entry && !entry.accessibilityHidden && !entry.input.disabled &&
    (overlay?.role === "menu" ? entry.input.getAttribute("role") === "menuitem"
      : entry.input.matches("button, input, textarea, select")));
  const cancelOverlay = () => {
    const id = overlay.id;
    act(() => overlay?.id === id ? app.tap(overlay.cancel) : undefined);
  };
  let pending = Promise.resolve();
  let reportedFocus = 0;
  let pendingFocusReports = 0;
  let syncingFocus = false;
  const fixed = { element: controlLayer, left: 0, top: 0, width, height };
  let frameRequest;
  let motionCompletion = 0;
  let acknowledgedMotion = 0;
  const finishMotion = () => {
    if (motionCompletion <= acknowledgedMotion || engine.hasLayoutAnimation()) return;
    const id = acknowledgedMotion = motionCompletion;
    act(() => app.finishMotion(id));
  };
  let inspected = [];
  const syncWebViews = createWebViews({
    onEvent: (id, event, isCurrent) => act(() => isCurrent() ? app.webEvent(id, event) : undefined),
    setBounds,
    scale: () => canvas.getBoundingClientRect().width / width,
    scroll: scrollWebView,
    applyScrollPosition,
  });
  const animate = () => {
    frameRequest = undefined;
    try {
      const layoutChanged = engine.hasLayoutAnimation();
      const follows = engine.advanceAnimation(performance.now());
      if (layoutChanged) {
        inspected = JSON.parse(engine.inspect());
        syncWebViews(inspected, layerFor);
        for (const node of inspected) {
          const entry = activeControls.get(node.id);
          if (entry && node.role !== "text") {
            setBounds(entry.input, node.bounds, layerFor(node));
            if (entry.usesNativeInput) entry.input.style.opacity = node.overlayOpacity ?? "";
          }
        }
      }
      finishMotion();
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
  const reportInputFocus = (input) => {
    if (syncingFocus || !app.focusInput) return;
    const binding = inputFocus.get(input);
    const id = binding && controls.contains(input) ? binding.id : 0;
    if (id === reportedFocus) return;
    reportedFocus = id;
    pendingFocusReports++;
    act(async () => {
      try {
        return await app.focusInput(id);
      } finally {
        pendingFocusReports--;
      }
    });
  };
  // Report the destination from focusout so moving between fields updates both bindings together.
  controls.addEventListener("focusin", (event) => reportInputFocus(event.target));
  controls.addEventListener("focusout", (event) => reportInputFocus(event.relatedTarget));
  const render = ({ scene, tree, message, navigationPages = [], presentationOverlay, animation, motionCompletion: completion, didRender }) => {
    if (tree) {
      const nextPage = navigationPages.at(-1);
      const pageChanged = currentPage !== nextPage;
      const scale = scrollScale() || 1;
      const focusedElement = document.activeElement;
      const focusedControl = pageChanged
        ? [...activeControls].find(([, entry]) => entry.input === focusedElement)?.[0]
        : undefined;
      const hadPreviewFocus = focusedControl !== undefined || focusedElement === presentation;
      let positions;
      if (pageChanged) {
        const offsets = readScroll(scale);
        positions = new Map(scrolling.map(({ id, appliedRevision }, index) =>
          [id, { ...offsets[index], revision: appliedRevision }]));
        if (currentPage !== undefined) {
          const focus = inputFocus.has(focusedElement) ? undefined : focusedControl;
          pageState.set(currentPage, { positions, focus });
        }
      }
      const motion = engine.setTree(
        JSON.stringify(tree), animation && JSON.stringify(animation), performance.now(), pageChanged,
      );
      device.toggleAttribute("data-drag-gestures", engine.hasGestureRegions());
      device.toggleAttribute("data-multitouch-gestures", engine.hasMultitouchRegions());
      syncingFocus = true;
      try {
        scrolling = syncScrollViewports(JSON.parse(engine.scrollViewports()), viewports, fixed, controls);
        inspected = JSON.parse(engine.inspect());
        overlay = presentationOverlay;
        const requestedInput = syncControls(
          inspected.filter((node) => !node.webView), activeControls, app, act, layerFor, overlay, inputFocus,
        );
        syncPresentation(presentation, overlay, inspected, activeControls);
        syncWebViews(inspected, layerFor);
        if (pageChanged) {
          const saved = pageState.get(nextPage);
          for (const entry of scrolling) {
            const { id, viewport, position } = entry;
            const offset = saved?.positions.get(id) ?? positions.get(id);
            if (position && (position.animated || offset?.revision !== position.revision)) {
              entry.appliedRevision = undefined;
              continue;
            }
            viewport.scrollLeft = (offset?.x ?? 0) * scale;
            viewport.scrollTop = (offset?.y ?? 0) * scale;
            entry.appliedRevision = position?.revision;
            entry.reportedOffset = undefined;
            entry.animating = false;
          }
          const savedControl = activeControls.get(saved?.focus);
          if (savedControl && !savedControl.accessibilityHidden && !savedControl.input.disabled &&
              !inputFocus.has(savedControl.input) && (hadPreviewFocus || focusedElement === document.body)) {
            savedControl.input.focus({ preventScroll: true });
          } else if (overlay && (hadPreviewFocus || focusedElement === document.body)) {
            const first = overlayFocusTargets()[0]?.input;
            const preferred = activeControls.get(overlay.preferredFocus)?.input;
            (preferred ?? first ?? presentation).focus({ preventScroll: true });
          } else if (hadPreviewFocus) {
            const target = [...activeControls.values()].find((entry) =>
              entry.role === "button" && !entry.accessibilityHidden && !entry.input.disabled);
            target?.input.focus({ preventScroll: true });
          }
          currentPage = nextPage;
          const retained = new Set(navigationPages);
          for (const page of pageState.keys()) {
            if (!retained.has(page)) pageState.delete(page);
          }
        }
        // A browser transition may already have superseded the state in this frame.
        if (pendingFocusReports === 0) {
          if (requestedInput) requestedInput.focus();
          else if (inputFocus.get(document.activeElement)?.focused === false) document.activeElement.blur();
          else if (document.activeElement !== focusedElement && controls.contains(focusedElement) &&
                   inputFocus.get(focusedElement)?.focused) focusedElement.focus({ preventScroll: true });
        }
      } finally {
        syncingFocus = false;
      }
      reportInputFocus(document.activeElement);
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
    if (completion !== undefined) motionCompletion = completion;
    finishMotion();
  };
  device.hidden = false;
  if (app.tree) controls.hidden = false;
  render(app);
  const eventPoint = (event) => {
    const bounds = canvas.getBoundingClientRect();
    return [
      (event.clientX - bounds.left) * width / bounds.width,
      (event.clientY - bounds.top) * height / bounds.height,
    ];
  };
  const controlAt = (x, y) => {
    scroll();
    return activeControls.get(engine.hitTest(x, y))?.input;
  };
  if (app.gesture) {
    installGestures(device, canvas, width, height,
      (x, y) => {
        scroll();
        return JSON.parse(engine.gestureRegions(x, y));
      },
      (id, value) => {
        const target = activeControls.get(id);
        if (target?.input.hasAttribute("data-context-menu")) {
          if (target.accessibilityHidden || target.input.disabled) return;
          target.input.focus({ preventScroll: true });
          act(() => app.gesture(id, value), id);
        } else {
          act(() => app.gesture(id, value));
        }
      },
      controlAt);
  }
  app.onUpdate?.(act);
  let displayResolution;
  let displayScale;
  const updateDisplayScale = () => {
    const scale = window.devicePixelRatio;
    if (scale === displayScale) return;
    displayScale = scale;
    displayResolution?.removeEventListener("change", updateDisplayScale);
    displayResolution = matchMedia(`(resolution: ${scale}dppx)`);
    displayResolution.addEventListener("change", updateDisplayScale);
    try {
      engine.setDisplayScale(scale);
      app.onDisplayScaleChange?.();
    } catch (error) {
      showError(error);
    }
  };
  window.addEventListener("resize", updateDisplayScale);
  updateDisplayScale();

  const reportHit = (x, y) => {
    const id = engine.hitTest(x, y);
    if (!app.tap) {
      status.textContent = id === undefined ? "No node hit." : `Node ${id} hit.`;
    } else if (id !== undefined) {
      const control = activeControls.get(id);
      if (control?.usesNativeInput || control?.role === "slider") control.input.focus();
      else act(() => app.tap(id), id);
    }
  };

  canvas.addEventListener("click", (event) => {
    if (!app.tree) reportHit(...eventPoint(event));
  });

  if (app.tree) {
    // The DOM elements provide focus and accessibility. Pointer activation follows
    // the engine's measured regions, including when a corner falls through to a control below.
    let pressedControl;
    const keepsInputFocus = (target) => target?.matches("button") &&
      inputFocus.get(document.activeElement)?.keepsFocusOnPointerTap;
    device.addEventListener("pointerdown", (event) => {
      if (event.isPrimary && event.button === 0) pressedControl = controlAt(...eventPoint(event));
    }, true);
    device.addEventListener("pointercancel", (event) => {
      if (event.isPrimary) pressedControl = undefined;
    }, true);
    device.addEventListener("mousedown", (event) => {
      if (event.button === 0 && (keepsInputFocus(pressedControl) ||
          (event.target.matches("#app-controls :is(button, input, textarea, select)") && event.target !== pressedControl))) {
        event.preventDefault();
      }
    }, true);
    device.addEventListener("click", (event) => {
      if (event.detail === 0 || event.target.closest(".web-view")) return;
      const [x, y] = eventPoint(event);
      const outside = overlay?.outside;
      if (outside && (x < outside.left || x > outside.right || y < outside.top || y > outside.bottom)) {
        pressedControl = undefined;
        event.preventDefault();
        event.stopPropagation();
        cancelOverlay();
        return;
      }
      const target = controlAt(x, y);
      const active = target === pressedControl ? target : undefined;
      pressedControl = undefined;
      if (active === event.target) return;
      event.preventDefault();
      event.stopPropagation();
      if (active && !active.hasAttribute("aria-hidden") && !keepsInputFocus(active)) active.focus({ preventScroll: true });
      if (active?.tagName === "BUTTON") active.click();
    }, true);
    document.addEventListener("keydown", (event) => {
      if (!overlay || event.defaultPrevented || !(device.contains(event.target) || event.target === document.body)) return;
      if (event.key === "Escape") {
        event.preventDefault();
        if (!event.repeat) cancelOverlay();
        return;
      }
      const targets = overlayFocusTargets().map(({ input }) => input);
      const index = targets.indexOf(event.target);
      if (event.key === "Tab" && overlay.role === "menu") {
        event.preventDefault();
        cancelOverlay();
      } else if (event.key === "Tab") {
        if (index === -1 || index === (event.shiftKey ? 0 : targets.length - 1)) {
          event.preventDefault();
          (targets.at(event.shiftKey ? -1 : 0) ?? presentation).focus();
        }
      } else if (overlay.role === "menu" && ["ArrowDown", "ArrowUp", "Home", "End"].includes(event.key)) {
        event.preventDefault();
        if (!targets.length) return;
        const next = event.key === "Home" ? 0 : event.key === "End" ? targets.length - 1
          : (index + targets.length + (event.key === "ArrowUp" ? -1 : 1)) % targets.length;
        targets[next].focus();
      }
    });
    canvas.setAttribute("aria-hidden", "true");
    const updateScroll = (event) => {
      try {
        scroll(event?.type === "scrollend" ? event.target : undefined);
      } catch (error) {
        showError(error);
      }
    };
    controls.addEventListener("scroll", updateScroll, true);
    controls.addEventListener("scrollend", updateScroll, true);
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

// Also runs inside the isolated web document, where CSS pixels are preview points.
function applyScrollPosition(element, { x, y, animated }, scale = 1) {
  const maxX = element.scrollWidth - element.clientWidth;
  const maxY = element.scrollHeight - element.clientHeight;
  const rtl = getComputedStyle(element).direction === "rtl";
  const left = Math.min(rtl ? 0 : maxX, Math.max(rtl ? -maxX : 0, x * scale));
  const top = Math.min(maxY, Math.max(0, y * scale));
  const moves = Math.abs(left - element.scrollLeft) >= 1 || Math.abs(top - element.scrollTop) >= 1;
  const smooth = animated === true && moves && !matchMedia("(prefers-reduced-motion: reduce)").matches;
  element.scrollTo({ left, top, behavior: smooth ? "smooth" : "instant" });
  return smooth;
}

function snapScrollPosition(element, interval, scale) {
  const stride = interval * scale;
  if (!Number.isFinite(stride) || stride < 1) return;
  const horizontal = element.dataset.axis === "horizontal";
  const offset = horizontal ? element.scrollLeft : element.scrollTop;
  const limit = horizontal ? element.scrollWidth - element.clientWidth : element.scrollHeight - element.clientHeight;
  const nearest = Math.min(limit, Math.max(0, Math.round(offset / stride) * stride));
  // The final content edge can be closer than the last full page.
  const target = Math.abs(limit - offset) < Math.abs(nearest - offset) ? limit : nearest;
  if (Math.abs(target - offset) < 1) return;
  element.scrollTo(horizontal ? { left: target, behavior: "instant" } : { top: target, behavior: "instant" });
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
    const { id, parent, bounds, axis, contentWidth, contentHeight, scrollEnabled = true, hitTestingDisabled } = spec;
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
    viewport.toggleAttribute("data-hit-testing-disabled", hitTestingDisabled === true);
    const { left, top, right, bottom } = bounds;
    const width = right - left;
    const height = bottom - top;
    setBounds(viewport, bounds, upperLayer);
    viewport.toggleAttribute("data-scroll-x", scrollEnabled && contentWidth > width);
    viewport.toggleAttribute("data-scroll-y", scrollEnabled && contentHeight > height);
    const canRefresh = !hitTestingDisabled && spec.listGestures?.refresh === true;
    const canSwipe = !hitTestingDisabled && spec.listGestures?.swipe === true;
    viewport.toggleAttribute("data-row-swipe", canSwipe);
    viewport.toggleAttribute("data-pull-to-refresh", canRefresh);
    if (canRefresh || canSwipe) viewport.dataset.listScrollId = id;
    else delete viewport.dataset.listScrollId;
    entry.canRefresh = canRefresh;
    content.style.width = `${100 * contentWidth / width}%`;
    content.style.height = `${100 * contentHeight / height}%`;
    Object.assign(layer, { left, top, width: contentWidth, height: contentHeight });
    entry.parent = parent;
    entry.scrollEnabled = scrollEnabled;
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

function syncPresentation(element, overlay, nodes, active) {
  element.hidden = !overlay;
  if (!overlay) return;
  element.setAttribute("role", overlay.role);
  element.setAttribute("aria-label", overlay.label);
  if (overlay.role === "menu") element.removeAttribute("aria-modal");
  else element.setAttribute("aria-modal", "true");
  const children = nodes.filter((node) => active.has(node.id) && !node.accessibilityHidden &&
    !node.accessibilitySuppressed && node.accessibilityParent == null &&
    (overlay.role !== "menu" || node.role === "button"));
  element.setAttribute("aria-owns", children.map((node) => accessibilityDOMId(node.id)).join(" "));
}

function syncControls(nodes, active, app, act, layerFor, overlay, inputFocus) {
  const present = new Set(nodes.map((node) => node.id));
  for (const [id, entry] of active) {
    if (present.has(id)) continue;
    entry.input.remove();
    active.delete(id);
  }
  const owned = new Map();
  for (const node of nodes) {
    const parent = node.accessibilityParent;
    if (parent == null || node.accessibilitySuppressed || node.accessibilityHidden) continue;
    if (!owned.has(parent)) owned.set(parent, []);
    owned.get(parent).push(accessibilityDOMId(node.id));
  }
  const positions = new Map();
  let requestedInput;
  for (const node of nodes) {
    const multiline = node.role === "textEditor";
    const field = node.role === "textField" || multiline;
    const picker = node.role === "picker";
    const slider = node.role === "slider";
    const pickerInput = node.picker;
    const progress = node.role === "progress";
    const passive = progress || node.role === "text" || node.role === "image" || node.accessibilityOnly === true;
    const surface = node.role === "decoration" && node.blocksTouchScroll === true;
    let entry = active.get(node.id);
    if (!entry) {
      const tag = surface ? "div" : picker ? "select" : multiline ? "textarea" :
        field || slider || pickerInput ? "input" : passive ? "span" : "button";
      const input = document.createElement(tag);
      if (surface) {
        input.className = "gesture-surface";
        input.setAttribute("aria-hidden", "true");
      } else if (field || picker) {
        if (field) {
          input.maxLength = 16384;
        }
        const edit = () => {
          const value = input.value;
          const current = active.get(node.id);
          if (!current || value === current.value) return;
          current.value = value;
          act(() => app.edit(node.id, value), node.id);
        };
        if (picker) {
          input.addEventListener("change", edit);
        } else {
          input.addEventListener("input", (event) => { if (!event.isComposing) edit(); });
          input.addEventListener("compositionend", edit);
          if (!multiline) {
            input.addEventListener("keydown", (event) => {
              if (event.key !== "Enter" || event.repeat || event.isComposing || input.disabled) return;
              const target = active.get(node.id)?.submitAction;
              if (target == null) return;
              event.preventDefault();
              act(() => app.tap(target), node.id);
            });
          }
        }
      } else if (slider) {
        input.type = "range";
        input.toggleAttribute("data-native-slider", node.native === true);
        const send = (event) => act(() => app.slider(node.id, event), node.id);
        if (node.native) installNativeSliderInput(input, send);
        else installSliderInput(input, send);
      } else if (pickerInput) {
        input.type = pickerInput.kind;
        input.className = "picker-input";
        input.addEventListener(pickerInput.kind === "color" ? "input" : "change", () => {
          const value = input.validity.valid ? input.value : "";
          act(() => app.edit(node.id, value), node.id);
        });
      } else if (progress) {
        input.className = "progress";
      } else if (passive) {
        input.className = node.role === "text" ? "label" : "accessibility-element";
        if (node.accessibilityGroup) {
          const activate = () => {
            const id = entry.accessibilityAction;
            if (id != null && !entry.accessibilityHidden) act(() => app.tap(id), id);
          };
          input.addEventListener("click", activate);
          input.addEventListener("keydown", (event) => {
            if (event.key !== "Enter" && event.key !== " ") return;
            event.preventDefault();
            if (!event.repeat) activate();
          });
        }
      } else {
        input.type = "button";
        input.addEventListener("mousedown", (event) => {
          if (entry.accessibilityHidden) event.preventDefault();
        });
        input.addEventListener("click", () => {
          if (!node.contextMenu) act(() => app.tap(node.id), node.id);
        });
        if (node.contextMenu) {
          input.dataset.contextMenu = node.id;
        }
      }
      entry = { role: node.role, input, usesNativeInput: field || picker || pickerInput != null || node.native === true };
      input.id = accessibilityDOMId(node.id);
      if (!passive) {
        input.addEventListener("focus", () => syncAccessibilityVisibility(entry));
        input.addEventListener("blur", () => syncAccessibilityVisibility(entry));
      }
      active.set(node.id, entry);
    }
    const { input } = entry;
    const layer = layerFor(node);
    if (surface) {
      setBounds(input, node.bounds, layer);
      if (input.parentElement !== layer.element) layer.element.append(input);
      continue;
    }
    syncAccessibility(input, node, owned.get(node.id)?.join(" "), overlay);
    const hidden = node.accessibilityHidden === true;
    if (hidden && !entry.accessibilityHidden && input === document.activeElement) input.blur();
    entry.accessibilityHidden = hidden;
    entry.accessibilitySuppressed = node.accessibilitySuppressed === true;
    entry.accessibilityAction = node.enabled ? node.accessibilityAction : undefined;
    syncAccessibilityVisibility(entry);
    if (node.role !== "text") setBounds(input, node.bounds, layer);
    if (node.accessibilityGroup) {
      if (entry.accessibilityAction != null && !hidden && !entry.accessibilitySuppressed) input.tabIndex = -1;
      else input.removeAttribute("tabindex");
    } else if (!passive) {
      input.disabled = !node.enabled;
      input.inert = hidden && node.hitTestingDisabled === true;
      input.style.pointerEvents = node.hitTestingDisabled || !node.enabled || node.contextMenu ? "none" : "";
      if (entry.accessibilityHidden || input.getAttribute("role") === "menuitem") input.tabIndex = -1;
      else input.removeAttribute("tabindex");
    }
    if (entry.usesNativeInput) input.style.opacity = node.overlayOpacity ?? "";
    if (field || picker) {
      if (node.role === "textField") {
        const type = node.secure ? "password" : "text";
        if (input.getAttribute("type") !== type) input.type = type;
        const { inputMode, enterKeyHint, submitAction } = node.textInput ?? {};
        if (inputMode) input.inputMode = inputMode;
        else input.removeAttribute("inputmode");
        if (enterKeyHint) input.enterKeyHint = enterKeyHint;
        else input.removeAttribute("enterkeyhint");
        entry.submitAction = submitAction;
      }
      if (picker) {
        const options = node.options ?? [];
        if (entry.options?.length !== options.length || options.some((option, index) => option !== entry.options[index])) {
          input.replaceChildren(...options.map((label, index) => new Option(label, String(index))));
          entry.options = options;
        }
      } else {
        if (!multiline) input.placeholder = node.label;
        const ink = node.foreground;
        input.style.setProperty("--input-ink", ink ? `rgb(${ink[0]} ${ink[1]} ${ink[2]} / ${ink[3] / 255})` : "");
        const previous = inputFocus.get(input);
        const next = node.enabled && !hidden ? node.inputFocus : undefined;
        if (next) {
          inputFocus.set(input, next);
          if (next.focused && (!previous?.focused || previous.id !== next.id)) requestedInput = input;
        } else if (previous) {
          inputFocus.delete(input);
        }
      }
      entry.value = node.value;
      if (input.value !== node.value) input.value = node.value;
    } else if (slider) {
      const { minimum, maximum, value, step = "any" } = node.range;
      input.min = minimum;
      input.max = maximum;
      input.step = step;
      if (input.valueAsNumber !== value) input.value = value;
      const tint = node.foreground;
      input.style.accentColor = tint ? `rgb(${tint[0]} ${tint[1]} ${tint[2]} / ${tint[3] / 255})` : "";
    } else if (pickerInput) {
      if (input.type !== pickerInput.kind) input.type = pickerInput.kind;
      input.min = pickerInput.minimum ?? "";
      input.max = pickerInput.maximum ?? "";
      if (input.value !== pickerInput.value) input.value = pickerInput.value;
    } else if (!progress && !node.accessibilityGroup) {
      const text = (passive ? node.accessibilityLabel ?? node.label : node.label) ?? "";
      if (input.textContent !== text) input.textContent = text;
    }
    const position = positions.has(layer) ? positions.get(layer) : layer.element.firstElementChild;
    if (input !== position) layer.element.insertBefore(input, position);
    positions.set(layer, input.nextElementSibling);
  }
  return requestedInput;
}

function accessibilityDOMId(id) {
  return `pilotclaw-ax-${id}`;
}

function syncAccessibilityVisibility({ input, accessibilityHidden, accessibilitySuppressed }) {
  // A search field or button inside a collapsed group is still a keyboard target.
  // Expose it while focused so assistive technology can follow keyboard interaction.
  if (accessibilityHidden || (accessibilitySuppressed && input !== document.activeElement)) {
    input.setAttribute("aria-hidden", "true");
  } else {
    input.removeAttribute("aria-hidden");
  }
}

function syncAccessibility(input, node, owns, overlay) {
  const role = node.contextMenu ? "button" :
    overlay?.role === "menu" && node.role === "button" && !node.accessibilityHidden ? "menuitem" : node.accessibilityRole;
  const name = node.accessibilityLabel ?? node.label;
  const nameFromAttribute = node.accessibilityGroup ||
    ["textField", "textEditor", "picker", "pickerInput"].includes(node.role) ||
    role === "img" || role === "group" || role === "progressbar";
  const pressed = node.accessibilitySelected && role === "button";
  const attributes = {
    role,
    "aria-label": node.role === "slider" ? name ?? "Slider" :
      node.contextMenu ? `Context actions for ${name ?? "view"}` :
      nameFromAttribute ? name : role ? node.accessibilityLabel : null,
    "aria-level": role === "heading" ? "2" : null,
    "aria-valuenow": role === "progressbar" && node.progressFraction != null ? String(node.progressFraction * 100) : null,
    "aria-checked": role === "switch" ? String(node.checked) : null,
    "aria-pressed": pressed ? "true" : null,
    "aria-current": node.accessibilitySelected && !pressed ? "true" : null,
    "aria-disabled": node.accessibilityAction != null && !node.enabled ? "true" : null,
    "aria-haspopup": node.contextMenu || node.menuTrigger ? "menu" : null,
    "aria-owns": owns,
    // Keep the latest name or value readable without requesting live announcements.
    "aria-live": node.updatesFrequently ? "off" : null,
    "data-accessibility-identifier": node.accessibilityIdentifier,
  };
  for (const [key, value] of Object.entries(attributes)) {
    if (value != null && input.getAttribute(key) !== value) input.setAttribute(key, value);
    else if (value == null) input.removeAttribute(key);
  }
}

const sliderKeys = new Map([
  ["ArrowLeft", "decrement"], ["ArrowDown", "decrement"],
  ["ArrowRight", "increment"], ["ArrowUp", "increment"],
  ["Home", "minimum"], ["End", "maximum"],
]);

function installNativeSliderInput(input, send) {
  let pointer;
  input.addEventListener("pointerdown", (event) => {
    if (input.disabled || pointer !== undefined || !event.isPrimary || event.button !== 0) return;
    pointer = event.pointerId;
    input.setPointerCapture(pointer);
    send({ kind: "begin" });
  });
  const finish = (event, kind) => {
    if (event.pointerId !== pointer) return;
    pointer = undefined;
    send({ kind });
  };
  input.addEventListener("pointerup", (event) => finish(event, "end"));
  input.addEventListener("pointercancel", (event) => finish(event, "cancel"));
  input.addEventListener("lostpointercapture", (event) => finish(event, "cancel"));
  input.addEventListener("input", () => send({ kind: "set", position: input.valueAsNumber, resync: true }));
}

function installSliderInput(input, send) {
  let pointer;
  const location = (event) => {
    const bounds = input.getBoundingClientRect();
    return (event.clientX - bounds.left) / bounds.width;
  };
  input.addEventListener("pointerdown", (event) => {
    if (input.disabled || pointer !== undefined || !event.isPrimary || event.button !== 0) return;
    event.preventDefault();
    if (input.tabIndex >= 0) input.focus({ preventScroll: true });
    pointer = event.pointerId;
    input.setPointerCapture(pointer);
    send({ kind: "begin", position: location(event) });
  });
  input.addEventListener("pointermove", (event) => {
    if (event.pointerId === pointer) send({ kind: "move", position: location(event) });
  });
  const finish = (event, kind) => {
    if (event.pointerId !== pointer) return;
    pointer = undefined;
    send({ kind, position: kind === "end" ? location(event) : undefined });
  };
  input.addEventListener("pointerup", (event) => finish(event, "end"));
  input.addEventListener("pointercancel", (event) => finish(event, "cancel"));
  input.addEventListener("lostpointercapture", (event) => finish(event, "cancel"));
  // The native range also has a touch handler. The preview uses the painted thumb's travel.
  const suppressNativeTouch = (event) => {
    if (pointer !== undefined) event.preventDefault();
  };
  input.addEventListener("touchstart", suppressNativeTouch, { passive: false });
  input.addEventListener("touchmove", suppressNativeTouch, { passive: false });
  input.addEventListener("keydown", (event) => {
    const kind = sliderKeys.get(event.key);
    if (!kind) return;
    event.preventDefault();
    send({ kind });
  });
  // Assistive technology can set the native range through the browser.
  input.addEventListener("input", () => {
    if (pointer === undefined) send({ kind: "set", position: input.valueAsNumber });
  });
}

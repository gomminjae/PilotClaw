const canvas = document.querySelector("#preview");
const status = document.querySelector("#status");
const controls = document.querySelector("#app-controls");
const controlLayer = document.querySelector("#control-layer");

async function loadApp() {
  const selected = new URLSearchParams(location.search).get("app");
  if (selected === "ios") {
    const { loadIOSApp } = await import("./ios-app.js");
    return loadIOSApp(canvas.width, canvas.height);
  }
  if (selected === "counter") {
    const { loadSwiftCounter } = await import("./swift-counter.js");
    return loadSwiftCounter();
  }

  const response = await fetch("./scene.json");
  if (!response.ok) {
    throw new Error(`Could not load scene (${response.status}).`);
  }
  return { scene: await response.text(), message: "WebGPU ready. Tap either rectangle." };
}

function showError(error) {
  console.error(error);
  status.textContent = `Preview failed: ${error.message ?? error}`;
}

async function start() {
  if (!navigator.gpu) {
    throw new Error("Open this page in a browser with WebGPU enabled.");
  }

  const [{ default: init, BrowserEngine }, app] = await Promise.all([
    import("./pkg/pilotclaw_engine.js"),
    loadApp(),
  ]);

  await init();
  const engine = await BrowserEngine.create(canvas);
  const activeControls = new Map();
  const scroll = () => {
    const height = controls.getBoundingClientRect().height;
    if (height) engine.setScrollOffset(controls.scrollTop * canvas.height / height);
  };
  const act = (action) => {
    try {
      render(action());
    } catch (error) {
      showError(error);
    }
  };
  const render = ({ scene, tree, message }) => {
    if (tree) {
      engine.setTree(JSON.stringify(tree));
      const height = engine.contentHeight();
      controls.toggleAttribute("data-scrollable", height > canvas.height);
      controlLayer.style.height = `${100 * height / canvas.height}%`;
      syncControls(JSON.parse(engine.inspect()), activeControls, app, act, height);
      scroll();
    } else {
      engine.setScene(scene);
    }
    if (status.textContent !== message) status.textContent = message;
  };
  render(app);

  const reportHit = (x, y) => {
    const id = engine.hitTest(x, y);
    if (!app.tap) {
      status.textContent = id === undefined ? "No node hit." : `Node ${id} hit.`;
    } else if (id !== undefined) {
      const control = activeControls.get(id);
      if (control?.role === "textField") control.input.focus();
      else act(() => app.tap(id));
    }
  };

  canvas.addEventListener("click", (event) => {
    const bounds = canvas.getBoundingClientRect();
    const x = (event.clientX - bounds.left) * canvas.width / bounds.width;
    const y = (event.clientY - bounds.top) * canvas.height / bounds.height;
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
    controls.addEventListener("scroll", updateScroll);
    new ResizeObserver(updateScroll).observe(controls);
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

function syncControls(nodes, active, app, act, height) {
  const present = new Set(nodes.map((node) => node.id));
  for (const [id, entry] of active) {
    if (present.has(id)) continue;
    entry.input.remove();
    active.delete(id);
  }
  let position = controlLayer.firstElementChild;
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
          if (input.value !== active.get(node.id)?.value) act(() => app.edit(node.id, input.value));
        };
        input.addEventListener("input", (event) => { if (!event.isComposing) edit(); });
        input.addEventListener("compositionend", edit);
      } else if (text) {
        input.className = "label";
      } else {
        input.type = "button";
        if (node.role === "toggle") input.setAttribute("role", "switch");
        input.addEventListener("click", () => act(() => app.tap(node.id)));
      }
      entry = { role: node.role, input };
      active.set(node.id, entry);
    }
    const { input } = entry;
    if (node.role !== "text") {
      const { left, top, right, bottom } = node.bounds;
      input.style.left = `${100 * left / canvas.width}%`;
      input.style.width = `${100 * (right - left) / canvas.width}%`;
      input.style.top = `${100 * top / height}%`;
      input.style.height = `${100 * (bottom - top) / height}%`;
      input.disabled = !node.enabled;
    }
    if (node.role === "toggle") input.setAttribute("aria-checked", String(node.checked));
    if (node.role === "textField") {
      input.setAttribute("aria-label", node.accessibilityLabel ?? node.label);
      input.placeholder = node.label;
      entry.value = node.value;
      if (input.value !== node.value) input.value = node.value;
    } else {
      input.textContent = node.label;
      if (node.accessibilityLabel) input.setAttribute("aria-label", node.accessibilityLabel);
      else input.removeAttribute("aria-label");
    }
    if (input !== position) controlLayer.insertBefore(input, position);
    position = input.nextElementSibling;
  }
}

start().catch(showError);

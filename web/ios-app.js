import { loadGuest } from "./guest.js";
import { createDownloads, downloadStatus } from "./downloads.js";
import { createTaskScheduler } from "./swift-tasks.mjs";

const directory = "./pkg/ios";
const maxHTTPMetadataBytes = 64 * 1024;
const dynamicTypeSizes = [
  "xSmall", "small", "medium", "large", "xLarge", "xxLarge", "xxxLarge",
  "accessibility1", "accessibility2", "accessibility3", "accessibility4", "accessibility5",
];

function httpMetadata(response) {
  return new TextEncoder().encode(JSON.stringify({
    url: response.url,
    statusCode: response.status,
    headers: Object.fromEntries(response.headers),
  }));
}

function resolveHTTP(guest, { id, successOnly, streamsBody }, { status, response, bytes, sequence }) {
  if (sequence !== undefined) {
    const input = response ? httpMetadata(response) : bytes;
    if (response && input.length > maxHTTPMetadataBytes) {
      guest.run("pilotclaw_app_resolve_http", id, downloadStatus.tooLarge, 0, 0);
    } else {
      guest.run("pilotclaw_app_receive_http", id, sequence, Number(Boolean(response)), guest.sendInput(input));
    }
    return;
  }
  if (streamsBody || status !== downloadStatus.success) {
    guest.run("pilotclaw_app_resolve_http", id, status, 0, 0);
    return;
  }
  if (successOnly) {
    const length = guest.sendInput(bytes);
    guest.run("pilotclaw_app_resolve_http", id, status, 0, length);
    return;
  }
  const metadata = httpMetadata(response);
  if (metadata.length > maxHTTPMetadataBytes) {
    guest.run("pilotclaw_app_resolve_http", id, downloadStatus.tooLarge, 0, 0);
    return;
  }
  const input = new Uint8Array(metadata.length + bytes.length);
  input.set(metadata);
  input.set(bytes, metadata.length);
  guest.sendInput(input);
  guest.run("pilotclaw_app_resolve_http", id, status, metadata.length, bytes.length);
}

async function fetchImage(name, file) {
  const path = file.split("/").map(encodeURIComponent).join("/");
  const response = await fetch(`${directory}/${path}`);
  if (!response.ok) throw new Error(`Could not load image "${name}" (${response.status}).`);
  return new Uint8Array(await response.arrayBuffer());
}

async function readImageIndex() {
  const index = await fetch(`${directory}/images.json`);
  if (index.status === 404) return { files: [] };
  if (!index.ok) throw new Error(`Could not load the image resource index (${index.status}).`);
  const indexData = await index.json();
  return Array.isArray(indexData) ? { files: indexData } : indexData;
}

async function prepareImages(engine, { files, fonts = [] }) {
  for (const file of fonts) {
    const response = await fetch(`${directory}/${file}`);
    if (!response.ok) throw new Error(`Could not load font "${file}" (${response.status}).`);
    engine.registerFont(new Uint8Array(await response.arrayBuffer()));
  }
  const catalog = new Map();
  for (const entry of files) {
    if (typeof entry === "string") {
      engine.registerImage(entry, await fetchImage(entry, entry));
    } else if (entry.error) {
      engine.registerUnavailableImage(entry.name, entry.error);
    } else {
      catalog.set(entry.resource ?? entry.name, entry);
    }
  }
  if (!catalog.size) return () => {};

  // Read named image references from the tree Swift emitted for this render.
  return (tree) => {
    const pending = new Set();
    const nodes = [tree];
    while (nodes.length) {
      const node = nodes.pop();
      if (!node || typeof node !== "object") continue;
      const resource = node.image?.path;
      const entry = catalog.get(resource);
      if (entry) {
        entry.load ??= fetchImage(entry.name, entry.path).then((bytes) => {
          const [width, height] = entry.pointSize ?? [];
          engine.registerCatalogImage(resource, entry.path, bytes, entry.scale, width, height);
        }).catch((error) => {
          entry.load = undefined;
          throw error;
        });
        pending.add(entry.load);
      }
      for (const child of Object.values(node)) {
        if (child && typeof child === "object") nodes.push(child);
      }
    }
    return Promise.all(pending);
  };
}

export async function loadIOSApp(width, height, engine) {
  let guest;
  let listener;
  let needsRefresh = false;
  let refreshQueued = false;
  let scrollGeometryChanged = false;
  let taskError;
  const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");
  const darkAppearance = matchMedia("(prefers-color-scheme: dark)");
  const hostDynamicTypeSize = new URLSearchParams(location.search).get("dynamicTypeSize");
  const dynamicTypeSize = dynamicTypeSizes.indexOf(hostDynamicTypeSize) + 1;
  let lastReduceMotion;
  let lastDarkAppearance;
  let lastDisplayScale;
  let lastScenePhase;
  const scenePhase = () => {
    // SwiftUI ScenePhase raw values in background, inactive, active order.
    if (document.visibilityState === "hidden") return 0;
    return document.hasFocus() ? 2 : 1;
  };
  const preferencesChanged = () =>
    lastReduceMotion !== reducedMotion.matches || lastDarkAppearance !== darkAppearance.matches ||
    lastDisplayScale !== devicePixelRatio || lastScenePhase !== scenePhase();
  const syncPreferences = () => {
    if (!preferencesChanged()) return;
    const reduce = reducedMotion.matches;
    const dark = darkAppearance.matches;
    const phase = scenePhase();
    const result = guest.run(
      "pilotclaw_app_set_preferences", Number(reduce), Number(dark), devicePixelRatio, phase, dynamicTypeSize,
    );
    if (result.status !== 0) throw new Error("Could not configure the iOS preview preferences.");
    lastReduceMotion = reduce;
    lastDarkAppearance = dark;
    lastDisplayScale = devicePixelRatio;
    lastScenePhase = phase;
  };
  const syncConnectivity = () => {
    guest.run("pilotclaw_app_set_connectivity", Number(navigator.onLine === true));
  };
  const requestRefresh = () => {
    needsRefresh = true;
    if (!listener || refreshQueued) return;
    refreshQueued = true;
    listener(() => {
      refreshQueued = false;
      needsRefresh = false;
      if (taskError) throw taskError;
      syncPreferences();
      remoteImages.flush(({ id, scale }, { status, bytes }) => {
        if (status === 0) {
          try {
            engine.registerRemoteImage(id, bytes, scale);
          } catch {
            status = 2;
          }
        }
        guest.run("pilotclaw_app_resolve_image", id, status);
      });
      httpRequests.flush((request, result) => resolveHTTP(guest, request, result));
      const result = guest.run("pilotclaw_app_refresh");
      const updateGeometry = scrollGeometryChanged;
      scrollGeometryChanged = false;
      if (updateGeometry && result.status === 0 && result.frame === undefined) {
        const feedback = engine.currentLayoutFeedback();
        if (feedback !== lastFeedback) return appFrame(sendLayoutFeedback(feedback));
      }
      return appFrame(result, true);
    });
  };
  const remoteImages = createDownloads(requestRefresh);
  const httpRequests = createDownloads(requestRefresh);
  const tasks = createTaskScheduler((tokens) => {
    let refresh = false;
    try {
      for (const token of tokens) {
        const { status } = guest.run("pilotclaw_app_run_task", token);
        if (status === 0) {
          refresh = true;
        } else if (status !== 1) {
          throw new Error("The iOS app could not resume a Swift task.");
        }
      }
    } catch (error) {
      tasks.dispose();
      taskError = error;
      refresh = true;
    }
    if (refresh) requestRefresh();
  });

  const index = readImageIndex();
  const [instance, loadImages, { names, fontNames, colors, bundles, templateImages, systemSymbolSizes }] = await Promise.all([
    loadGuest(directory, "App.wasm", "PILOTCLAW_FRAME ", {
      pilotclaw_tasks: tasks.imports,
      pilotclaw_http: { acknowledge: httpRequests.acknowledge },
    }, index),
    index.then((manifest) => prepareImages(engine, manifest)),
    index,
  ]);
  guest = instance;
  let activeBitmaps = new Set();
  let currentPage;
  let currentOverlay;
  const emptyFeedback = '{"uiViews":[],"geometry":[],"hostedViews":[]}';
  let lastFeedback = emptyFeedback;
  const sendLayoutFeedback = (feedback) => {
    const response = guest.run("pilotclaw_app_layout_views", guest.sendInput(feedback));
    if (response.status === 0) lastFeedback = feedback;
    return response;
  };
  const appFrame = async (result, allowUnchanged = false) => {
    if (allowUnchanged && result.status === 0 && result.frame === undefined) return;
    const readFrame = (response) => {
      const frame = response.frame === undefined ? {} : JSON.parse(response.frame);
      if (response.status !== 0 || frame.error || !frame.root) {
        throw new Error(frame.error ?? "The iOS app did not publish its view tree.");
      }
      return frame;
    };
    let frame = readFrame(result);
    let animation = frame.animation;
    const openURLs = [...frame.openURLs ?? []];
    const previousBitmaps = new Set(activeBitmaps);
    for (let pass = 0; ; pass++) {
      await loadImages(frame.root);
      for (const { id, png, scale } of frame.bitmapUploads ?? []) {
        const bytes = Uint8Array.from(atob(png), (character) => character.charCodeAt(0));
        engine.registerBitmap(id, bytes, scale);
        previousBitmaps.add(id);
      }
      const retainScroll = currentPage === frame.navigationPages?.at(-1) || Boolean(frame.presentationOverlay || currentOverlay);
      const feedback = frame.needsLayoutFeedback
        ? engine.measureLayout(JSON.stringify(frame.root), retainScroll)
        : emptyFeedback;
      if (feedback === lastFeedback) break;
      if (pass >= 4) throw new Error("View layout feedback did not settle.");
      frame = readFrame(sendLayoutFeedback(feedback));
      openURLs.push(...frame.openURLs ?? []);
      animation = frame.animation ?? animation;
    }
    const nextBitmaps = new Set(frame.bitmapIDs ?? []);
    activeBitmaps = nextBitmaps;
    const released = remoteImages.sync(frame.remoteImages ?? []);
    httpRequests.sync(frame.httpRequests ?? []);
    return {
      tree: frame.root,
      message: frame.title || "iOS app ready",
      navigationPages: frame.navigationPages,
      presentationOverlay: frame.presentationOverlay,
      animation,
      motionCompletion: frame.motionCompletion,
      didRender: () => {
        currentPage = frame.navigationPages?.at(-1);
        currentOverlay = frame.presentationOverlay;
        for (const url of openURLs) {
          const parsed = new URL(url);
          if (["http:", "https:", "mailto:", "tel:"].includes(parsed.protocol)) {
            window.open(parsed.href, "_blank", "noopener,noreferrer");
          }
        }
        for (const id of released) engine.releaseRemoteImage(id);
        for (const id of previousBitmaps) {
          if (!nextBitmaps.has(id)) engine.releaseBitmap(id);
        }
      },
    };
  };

  guest.run("pilotclaw_app_install_executors");
  syncPreferences();
  syncConnectivity();
  if (names) {
    const length = guest.sendInput(JSON.stringify({ names, fontNames, colors, bundles, templateImages, systemSymbolSizes }));
    const configured = guest.run("pilotclaw_app_set_images", length);
    if (configured.status !== 0) {
      throw new Error(JSON.parse(configured.frame ?? "{}").error ?? "Could not configure bundled images.");
    }
  }

  const entry = guest.run("__main_argc_argv", 0, 0);
  if (entry.frame) {
    const frame = JSON.parse(entry.frame);
    if (frame.error) throw new Error(frame.error);
  }
  return {
    ...await appFrame(guest.run("pilotclaw_app_mount", width, height)),
    finishMotion: (id) => appFrame(guest.run("pilotclaw_app_finish_motion", id), true),
    tap: (id) => appFrame(guest.run("pilotclaw_app_tap", id)),
    recordScroll: (id, revision, x, y, finished) => appFrame(
      guest.run("pilotclaw_app_record_scroll", id, revision, x, y, Number(finished)), true),
    onScrollGeometryChange() {
      scrollGeometryChanged = true;
      requestRefresh();
    },
    edit: (id, value) => appFrame(guest.run("pilotclaw_app_edit", id, guest.sendInput(value))),
    focusInput: (id) => appFrame(guest.run("pilotclaw_app_focus_input", id), true),
    slider: (id, event) => appFrame(guest.run("pilotclaw_app_slider", id,
      guest.sendInput(JSON.stringify(event))), true),
    gesture: (id, value) => appFrame(guest.run("pilotclaw_app_gesture", id,
      guest.sendInput(JSON.stringify(value))), true),
    webEvent: (id, event) => appFrame(guest.run("pilotclaw_app_web_event", id,
      guest.sendInput(JSON.stringify(event))), true),
    onDisplayScaleChange() {
      if (preferencesChanged()) requestRefresh();
    },
    onUpdate(callback) {
      listener = callback;
      reducedMotion.addEventListener("change", requestRefresh);
      darkAppearance.addEventListener("change", requestRefresh);
      document.addEventListener("visibilitychange", requestRefresh);
      window.addEventListener("focus", requestRefresh);
      window.addEventListener("blur", requestRefresh);
      if (guest.observesPreferences) {
        window.addEventListener("storage", (event) => {
          if (guest.observesPreferences(event)) requestRefresh();
        });
      }
      window.addEventListener("online", syncConnectivity);
      window.addEventListener("offline", syncConnectivity);
      syncConnectivity();
      if (needsRefresh || preferencesChanged()) requestRefresh();
    },
  };
}

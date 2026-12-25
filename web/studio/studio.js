const example = `import SwiftUI

struct ContentView: View {
    @State private var count = 0

    var body: some View {
        VStack(spacing: 20) {
            Text("Preview counter")
                .font(.title.bold())
            Text("Taps: \\(count)")
            Button("Tap me") { count += 1 }
        }
        .padding()
    }
}
`;

const form = document.getElementById("build");
const kind = document.getElementById("kind");
const sample = document.getElementById("sample");
const source = document.getElementById("source");
const project = document.getElementById("project");
const xcodeProject = document.getElementById("xcode-project");
const xcodeTarget = document.getElementById("xcode-target");
const xcodeTargetField = document.getElementById("xcode-target-field");
const submit = document.getElementById("submit");
const status = document.getElementById("status");
const error = document.getElementById("error");
const share = document.getElementById("share");
const embed = document.getElementById("embed");
const previewLink = document.getElementById("preview-link");
const publish = document.getElementById("publish");
const published = document.getElementById("published");
const open = document.getElementById("open");
const frame = document.getElementById("preview");
const empty = document.getElementById("empty");
const hosting = document.getElementById("hosting");
const folder = document.getElementById("folder");
const copyStatus = document.getElementById("copy-status");
let working = false;

function loadExample() {
  source.value = example;
}

loadExample();
sample.addEventListener("click", () => {
  loadExample();
  source.focus();
});

function updateProjectFields() {
  const isExpo = kind.value === "expo";
  const isXcode = kind.value === "xcode";
  const targetsLoaded = xcodeTarget.options.length > 0;
  document.getElementById("swift-fields").hidden = kind.value !== "swift";
  document.getElementById("expo-fields").hidden = !isExpo;
  document.getElementById("xcode-fields").hidden = !isXcode;
  xcodeTargetField.hidden = !targetsLoaded;
  source.disabled = working || kind.value !== "swift";
  sample.disabled = working;
  project.disabled = working || !isExpo;
  xcodeProject.disabled = working || !isXcode;
  xcodeTarget.disabled = working || !isXcode || !targetsLoaded;
  submit.textContent = isXcode && !targetsLoaded ? "Find app targets" : "Build preview";
  submit.disabled = working || (isXcode && targetsLoaded && !xcodeTarget.value);
  kind.disabled = working;
  publish.disabled = working;
}

function clearStatus() {
  error.hidden = true;
  status.textContent = "";
}

kind.addEventListener("change", () => {
  clearStatus();
  updateProjectFields();
});
xcodeProject.addEventListener("input", () => {
  xcodeTarget.replaceChildren();
  clearStatus();
  updateProjectFields();
});
xcodeTarget.addEventListener("change", () => {
  clearStatus();
  updateProjectFields();
});
updateProjectFields();

function setWorking(value) {
  working = value;
  updateProjectFields();
}

function showTargets(targets) {
  const duplicates = new Set();
  const names = new Set();
  for (const { name } of targets) {
    if (names.has(name)) duplicates.add(name);
    names.add(name);
  }
  xcodeTarget.replaceChildren();
  if (targets.length > 1) {
    const placeholder = new Option("Choose an app target", "", true, true);
    placeholder.disabled = true;
    xcodeTarget.add(placeholder);
  }
  for (const {name, project} of targets) {
    const label = duplicates.has(name) ? `${name} · ${project}` : name;
    const option = new Option(label, name);
    option.dataset.project = project;
    xcodeTarget.add(option);
  }
}

const width = 390;
const height = 560;

function previewURL(path, isExpo) {
  const url = new URL(path);
  if (!isExpo) {
    url.searchParams.set("width", width);
    url.searchParams.set("height", height);
  }
  return url.href;
}

function setEmbed(url, isExpo) {
  previewLink.value = previewURL(url, isExpo);
  const iframe = document.createElement("iframe");
  iframe.setAttribute("src", previewLink.value);
  iframe.setAttribute("title", "Interactive app preview");
  iframe.setAttribute("width", width);
  iframe.setAttribute("height", height);
  iframe.setAttribute("loading", "lazy");
  iframe.setAttribute("style", "max-width: 100%; border: 0");
  embed.value = iframe.outerHTML;
  copyStatus.textContent = "";
}

async function publishPreview(url, isExpo) {
  if (working) return;
  setWorking(true);
  error.hidden = true;
  hosting.textContent = "Pushing this preview to GitHub Pages…";
  try {
    const response = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: "{}",
    });
    const result = await response.json();
    if (!response.ok) throw new Error(result.error);
    setEmbed(result.embed_url, isExpo);
    published.href = previewURL(result.embed_url, isExpo);
    published.hidden = false;
    publish.hidden = true;
    hosting.textContent = "GitHub Pages is deploying the preview. The public embed will load once deployment finishes.";
  } catch (failure) {
    hosting.textContent = "Publishing failed. Your local preview is still available.";
    error.textContent = failure.message;
    error.hidden = false;
  } finally {
    setWorking(false);
  }
}

function showPreview(result, isExpo) {
  frame.src = previewURL(result.preview_url, isExpo);
  frame.hidden = false;
  empty.hidden = true;
  open.href = frame.src;

  setEmbed(result.embed_url, isExpo);
  published.hidden = true;
  publish.hidden = !result.publish_url;
  publish.onclick = result.publish_url ? () => publishPreview(result.publish_url, isExpo) : null;
  if (result.pages_repository) {
    hosting.textContent = `Publish this export to ${result.pages_repository} (${result.pages_branch}) to get a public iframe.`;
  } else {
    hosting.textContent = result.local_only
      ? "This code points to your local preview. Set an HTTPS base URL and host the export to share it."
      : "Host the export at the configured HTTPS URL before using this code.";
  }
  folder.textContent = `Export folder: ${result.folder}`;
  share.hidden = false;
}

form.addEventListener("submit", async (event) => {
  event.preventDefault();
  if (working) return;
  const isExpo = kind.value === "expo";
  const isXcode = kind.value === "xcode";
  const discovery = isXcode && xcodeTarget.options.length === 0;
  const value = isXcode ? xcodeProject.value : isExpo ? project.value : source.value;
  const payload = { kind: kind.value, source: value };
  if (isXcode && !discovery) {
    const selected = xcodeTarget.selectedOptions[0];
    if (!selected?.value) return;
    payload.target = selected.value;
    payload.targetProject = selected.dataset.project;
  }
  setWorking(true);
  error.hidden = true;
  status.textContent = discovery ? "Reading app targets…" : "Building and checking preview…";
  let focusTarget = false;
  let failureStatus = discovery ? "Could not read app targets" : "Build failed";
  try {
    const response = await fetch(discovery ? "/api/xcode/targets" : "/api/previews", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    const result = await response.json();
    if (!response.ok) {
      const failures = {
        "source": "Source import failed",
        "swift-build": "WebAssembly build failed",
        "first-screen": "First screen failed to render",
        "export": "Could not save the preview",
      };
      failureStatus = failures[result.phase] ?? failureStatus;
      throw new Error(result.error);
    }
    if (discovery) {
      showTargets(result.targets);
      status.textContent = result.targets.length > 1 ? "Choose an app target" : "";
      focusTarget = true;
    } else {
      showPreview(result, isExpo);
      status.textContent = "Preview built";
    }
  } catch (failure) {
    status.textContent = failureStatus;
    error.textContent = failure.message;
    error.hidden = false;
  } finally {
    setWorking(false);
    if (focusTarget) xcodeTarget.focus();
  }
});

async function copyField(field, label) {
  try {
    await navigator.clipboard.writeText(field.value);
    copyStatus.textContent = `${label} copied`;
  } catch {
    field.focus();
    field.select();
    copyStatus.textContent = `${label} selected`;
  }
}

document.getElementById("copy").addEventListener("click", () => copyField(embed, "Embed code"));
document.getElementById("copy-link").addEventListener("click", () => copyField(previewLink, "Preview link"));

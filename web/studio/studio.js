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
const source = document.getElementById("source");
const project = document.getElementById("project");
const submit = document.getElementById("submit");
const status = document.getElementById("status");
const error = document.getElementById("error");
const share = document.getElementById("share");
const embed = document.getElementById("embed");
const publish = document.getElementById("publish");
const published = document.getElementById("published");
const open = document.getElementById("open");
const frame = document.getElementById("preview");
const empty = document.getElementById("empty");
const hosting = document.getElementById("hosting");
const folder = document.getElementById("folder");
const copyStatus = document.getElementById("copy-status");

function loadExample() {
  source.value = example;
}

loadExample();
document.getElementById("sample").addEventListener("click", () => {
  loadExample();
  source.focus();
});

function updateProjectFields() {
  const isExpo = kind.value === "expo";
  document.getElementById("swift-fields").hidden = isExpo;
  document.getElementById("expo-fields").hidden = !isExpo;
  source.disabled = isExpo;
  project.disabled = !isExpo;
}

kind.addEventListener("change", updateProjectFields);
updateProjectFields();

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
  const iframe = document.createElement("iframe");
  iframe.setAttribute("src", previewURL(url, isExpo));
  iframe.setAttribute("title", "Interactive app preview");
  iframe.setAttribute("width", width);
  iframe.setAttribute("height", height);
  iframe.setAttribute("loading", "lazy");
  iframe.setAttribute("style", "max-width: 100%; border: 0");
  embed.value = iframe.outerHTML;
  copyStatus.textContent = "";
}

async function publishPreview(url, isExpo) {
  publish.disabled = true;
  submit.disabled = true;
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
    publish.disabled = false;
    submit.disabled = false;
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
  const isExpo = kind.value === "expo";
  const value = isExpo ? project.value : source.value;
  kind.disabled = true;
  submit.disabled = true;
  publish.disabled = true;
  error.hidden = true;
  status.textContent = "Building preview…";
  try {
    const response = await fetch("/api/previews", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ kind: kind.value, source: value }),
    });
    const result = await response.json();
    if (!response.ok) throw new Error(result.error);
    showPreview(result, isExpo);
    status.textContent = "Preview ready";
  } catch (failure) {
    status.textContent = "Build failed";
    error.textContent = failure.message;
    error.hidden = false;
  } finally {
    kind.disabled = false;
    submit.disabled = false;
    publish.disabled = false;
  }
});

document.getElementById("copy").addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(embed.value);
    copyStatus.textContent = "Copied";
  } catch {
    embed.focus();
    embed.select();
    copyStatus.textContent = "Embed code selected";
  }
});

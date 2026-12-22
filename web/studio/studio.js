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
const source = document.getElementById("source");
const submit = document.getElementById("submit");
const status = document.getElementById("status");
const error = document.getElementById("error");
const share = document.getElementById("share");
const embed = document.getElementById("embed");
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

const width = 390;
const height = 560;

function previewURL(path) {
  const url = new URL(path);
  url.searchParams.set("width", width);
  url.searchParams.set("height", height);
  return url.href;
}

function showPreview(result) {
  frame.src = previewURL(result.preview_url);
  frame.hidden = false;
  empty.hidden = true;
  open.href = frame.src;

  const iframe = document.createElement("iframe");
  iframe.setAttribute("src", previewURL(result.embed_url));
  iframe.setAttribute("title", "Interactive app preview");
  iframe.setAttribute("width", width);
  iframe.setAttribute("height", height);
  iframe.setAttribute("loading", "lazy");
  iframe.setAttribute("style", "max-width: 100%; border: 0");
  embed.value = iframe.outerHTML;
  hosting.textContent = result.local_only
    ? "This code points to your local preview. Set an HTTPS base URL and host the export to share it."
    : "Host the export at the configured HTTPS URL before using this code.";
  folder.textContent = `Export folder: ${result.folder}`;
  copyStatus.textContent = "";
  share.hidden = false;
}

form.addEventListener("submit", async (event) => {
  event.preventDefault();
  submit.disabled = true;
  error.hidden = true;
  status.textContent = "Building preview…";
  try {
    const response = await fetch("/api/previews", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ source: source.value }),
    });
    const result = await response.json();
    if (!response.ok) throw new Error(result.error);
    showPreview(result);
    status.textContent = "Preview ready";
  } catch (failure) {
    status.textContent = "Build failed";
    error.textContent = failure.message;
    error.hidden = false;
  } finally {
    submit.disabled = false;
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

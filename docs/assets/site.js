const tabBar = document.querySelector(".showcase-tabs");
if (tabBar) {
  const tabs = Array.from(tabBar.querySelectorAll("button"));
  tabBar.hidden = false;
  tabBar.addEventListener("click", (event) => {
    const selected = event.target.closest("button");
    if (!selected) return;

    for (const tab of tabs) {
      const active = tab === selected;
      tab.setAttribute("aria-pressed", String(active));
      document.getElementById(tab.getAttribute("aria-controls")).hidden = !active;
    }
  });
}

if (navigator.clipboard) {
  const feedback = new WeakMap();
  const status = document.createElement("span");
  status.className = "copy-status";
  status.setAttribute("role", "status");
  document.body.append(status);

  for (const button of document.querySelectorAll("[data-copy]")) {
    button.hidden = false;
    button.addEventListener("click", async () => {
      const code = button.closest(".listing, figcaption").querySelector("code");
      clearTimeout(feedback.get(button));
      try {
        await navigator.clipboard.writeText(code.textContent.trimEnd());
        button.textContent = "Copied";
        status.textContent = "Copied to clipboard.";
      } catch {
        button.textContent = "Copy failed";
        status.textContent = "Copy failed. Select the text to copy it manually.";
      }
      feedback.set(button, setTimeout(() => {
        button.textContent = "Copy";
        status.textContent = "";
      }, 1800));
    });
  }
}

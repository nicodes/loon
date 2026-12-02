const pageSections = Array.from(document.querySelectorAll('.on-page a[href^="#"]'), (link) => ({
  link,
  section: document.getElementById(link.hash.slice(1)),
})).filter(({ section }) => section);

if (pageSections.length) {
  const page = document.documentElement;
  let current;
  let frame;

  function updateSection() {
    frame = undefined;
    const readingLine = (parseFloat(getComputedStyle(page).scrollPaddingTop) || 0) + 1;
    let selected = pageSections[0];
    if (window.scrollY > 0 && window.scrollY + page.clientHeight >= page.scrollHeight - 1) {
      selected = pageSections[pageSections.length - 1];
    } else {
      for (const entry of pageSections) {
        if (entry.section.getBoundingClientRect().top > readingLine) break;
        selected = entry;
      }
    }

    if (selected === current) return;
    current?.link.removeAttribute("aria-current");
    selected.link.setAttribute("aria-current", "location");
    current = selected;
  }

  function scheduleUpdate() {
    if (frame === undefined) frame = requestAnimationFrame(updateSection);
  }

  window.addEventListener("scroll", scheduleUpdate, { passive: true });
  window.addEventListener("resize", scheduleUpdate);
  window.addEventListener("pageshow", scheduleUpdate);
  updateSection();
}

const showcaseControls = document.querySelector(".showcase-controls");
if (showcaseControls) {
  const buttons = showcaseControls.querySelectorAll("button");
  const command = document.querySelector(".showcase .command-bar");
  const commandText = command.querySelector("code");
  const copyButton = command.querySelector("[data-copy]");
  showcaseControls.hidden = false;
  showcaseControls.addEventListener("click", (event) => {
    const selected = event.target.closest("button");
    if (!selected || selected.getAttribute("aria-pressed") === "true") return;

    commandText.textContent = selected.dataset.command;
    delete copyButton.dataset.copyState;

    for (const button of buttons) {
      const active = button === selected;
      button.setAttribute("aria-pressed", String(active));
      document.getElementById(button.getAttribute("aria-controls")).hidden = !active;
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
      const code = button.closest(".listing, .command-bar").querySelector("code");
      const text = code.textContent.trimEnd();
      let state = "copied";
      try {
        await navigator.clipboard.writeText(text);
      } catch {
        state = "failed";
      }
      clearTimeout(feedback.get(button));
      if (code.textContent.trimEnd() === text) button.dataset.copyState = state;
      status.textContent = state === "copied"
        ? "Copied to clipboard."
        : "Copy failed. Select the text to copy it manually.";
      feedback.set(button, setTimeout(() => {
        delete button.dataset.copyState;
        status.textContent = "";
      }, 1800));
    });
  }
}

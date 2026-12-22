const filter = document.getElementById("api-filter");
if (filter) {
  const items = Array.from(document.querySelectorAll(".api-item"), (element) => ({
    element,
    text: `${element.dataset.api} ${element.querySelector(".api-sig").textContent}`.toLowerCase(),
  }));
  const modules = Array.from(document.querySelectorAll(".api-module"));
  const groups = Array.from(document.querySelectorAll(".api-group"));
  const count = document.getElementById("api-count");

  function apply() {
    const terms = filter.value.toLowerCase().split(/\s+/).filter(Boolean);
    let shown = 0;
    for (const item of items) {
      const match = terms.every((term) => item.text.includes(term));
      item.element.hidden = !match;
      if (match) shown++;
    }
    for (const module of modules) module.hidden = !module.querySelector(".api-item:not([hidden])");
    for (const group of groups) group.hidden = !group.querySelector(".api-module:not([hidden])");
    count.textContent = terms.length ? `${shown} of ${items.length} items` : "";
  }

  filter.addEventListener("input", apply);
  window.addEventListener("hashchange", () => {
    const target = document.getElementById(location.hash.slice(1));
    if (target?.closest("[hidden]")) {
      filter.value = "";
      apply();
      target.scrollIntoView();
    }
  });
  apply();
}

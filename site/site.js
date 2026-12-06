const choices = [...document.querySelectorAll("[data-case]")];
const panels = [...document.querySelectorAll(".case-panel")];

function selectCase(id) {
  if (!panels.some((panel) => panel.id === id)) return;
  panels.forEach((panel) => {
    panel.hidden = panel.id !== id;
  });
  choices.forEach((choice) => {
    if (choice.dataset.case === id) choice.setAttribute("aria-current", "true");
    else choice.removeAttribute("aria-current");
  });
}

selectCase(
  panels.some((panel) => `#${panel.id}` === location.hash)
    ? location.hash.slice(1)
    : "spm",
);

choices.forEach((choice) =>
  choice.addEventListener("click", (event) => {
    event.preventDefault();
    const id = choice.dataset.case;
    selectCase(id);
    if (location.hash !== `#${id}`) {
      history.pushState(null, "", `#${id}`);
    }
  }),
);

function syncFromHash() {
  selectCase(location.hash.slice(1) || "spm");
}

window.addEventListener("hashchange", syncFromHash);
window.addEventListener("popstate", syncFromHash);

document.querySelectorAll(".copy-button").forEach((button) => {
  button.hidden = false;
  let resetTimer = null;
  button.addEventListener("click", async () => {
    const command = button.closest(".command");
    const code = command.querySelector("code");
    if (resetTimer) {
      clearTimeout(resetTimer);
      resetTimer = null;
    }
    button.disabled = true;
    try {
      await Promise.race([
        navigator.clipboard.writeText(code.textContent),
        new Promise((_, reject) =>
          setTimeout(() => reject(new Error("Clipboard timeout")), 1500),
        ),
      ]);
      button.textContent = document.body.dataset.copied;
      resetTimer = setTimeout(() => {
        button.textContent = document.body.dataset.copy;
      }, 2000);
    } catch {
      const selection = window.getSelection();
      const range = document.createRange();
      range.selectNodeContents(code);
      selection.removeAllRanges();
      selection.addRange(range);
      button.textContent = document.body.dataset.copyFailed;
      resetTimer = setTimeout(() => {
        button.textContent = document.body.dataset.copy;
      }, 3000);
    } finally {
      button.disabled = false;
    }
  });
});

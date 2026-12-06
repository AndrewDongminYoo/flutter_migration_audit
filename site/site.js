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

// Edge-to-edge command builder (matches lib/src/edge_to_edge/versions.dart)
const builderSection = document.getElementById("builder");
if (builderSection) {
  const versionPattern = /^([0-9]+)\.([0-9]+)(?:\.([0-9]+))?(?:[-+][^\n]*)?$/;
  const supportedRanges = {
    "3.24->3.27": { caseId: "android15", attr: "data-range-15" },
    "3.32->3.35": { caseId: "android16", attr: "data-range-16" },
    "3.32->3.50": { caseId: "android16", attr: "data-range-16" },
  };

  const fromInput = document.getElementById("builder-from");
  const toInput = document.getElementById("builder-to");
  const appInput = document.getElementById("builder-input");
  const jsonInput = document.getElementById("builder-json");
  const resultBox = builderSection.querySelector(".builder-result");
  const statusEl = document.getElementById("builder-status");
  const caseLinkEl = document.getElementById("builder-case-link");
  const commandEl = document.getElementById("builder-command");
  const copyBtn = document.getElementById("builder-copy");
  const errorEl = document.getElementById("builder-error");
  const presetButtons = [
    ...builderSection.querySelectorAll("[data-preset-from]"),
  ];

  function quoteArg(value) {
    if (/^[A-Za-z0-9_./~:-]+$/.test(value)) return value;
    return `'${value.replace(/'/g, "'\\''")}'`;
  }

  function syncPresets(from, to) {
    presetButtons.forEach((btn) => {
      const match =
        btn.dataset.presetFrom === from && btn.dataset.presetTo === to;
      btn.setAttribute("aria-pressed", match ? "true" : "false");
    });
  }

  function updateBuilder() {
    const from = fromInput.value.trim();
    const to = toInput.value.trim();
    const inputPath = appInput.value.trim();
    const useJson = jsonInput.checked;

    syncPresets(from, to);

    const fromMatch = versionPattern.exec(from);
    const toMatch = versionPattern.exec(to);
    if (!fromMatch || !toMatch) {
      resultBox.dataset.state = "error";
      statusEl.hidden = true;
      caseLinkEl.hidden = true;
      errorEl.hidden = false;
      errorEl.textContent = builderSection.dataset.errorFormat;
      copyBtn.disabled = true;
      return;
    }

    const key = `${Number(fromMatch[1])}.${Number(fromMatch[2])}->${Number(toMatch[1])}.${Number(toMatch[2])}`;
    const supported = supportedRanges[key];
    if (!supported) {
      resultBox.dataset.state = "error";
      statusEl.hidden = true;
      caseLinkEl.hidden = true;
      errorEl.hidden = false;
      errorEl.textContent = builderSection.dataset.errorRange;
      copyBtn.disabled = true;
      return;
    }

    const parts = [
      "flutter_migration_audit",
      "edge-to-edge",
      "--from",
      quoteArg(from),
      "--to",
      quoteArg(to),
    ];
    if (inputPath && inputPath !== ".") {
      parts.push("--input", quoteArg(inputPath));
    }
    if (useJson) {
      parts.push("--json");
    }

    resultBox.dataset.state = "ok";
    statusEl.hidden = false;
    statusEl.textContent = builderSection.getAttribute(supported.attr) || "";
    caseLinkEl.hidden = false;
    caseLinkEl.setAttribute("href", `#${supported.caseId}`);
    caseLinkEl.dataset.targetCase = supported.caseId;
    commandEl.textContent = parts.join(" ");
    errorEl.hidden = true;
    errorEl.textContent = "";
    copyBtn.disabled = false;
  }

  presetButtons.forEach((btn) => {
    btn.addEventListener("click", () => {
      fromInput.value = btn.dataset.presetFrom;
      toInput.value = btn.dataset.presetTo;
      updateBuilder();
    });
  });

  caseLinkEl.addEventListener("click", () => {
    if (caseLinkEl.dataset.targetCase) {
      selectCase(caseLinkEl.dataset.targetCase);
    }
  });

  [fromInput, toInput, appInput].forEach((input) =>
    input.addEventListener("input", updateBuilder),
  );
  jsonInput.addEventListener("change", updateBuilder);
  updateBuilder();
}

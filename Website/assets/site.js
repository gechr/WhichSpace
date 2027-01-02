// Theme and pause buttons, demo clock and dragging, copy buttons and search. Everything else on the site works without JavaScript.
const root = document.documentElement;
const themeButton = document.querySelector(".theme");
const systemDark = matchMedia("(prefers-color-scheme: dark)");
const systemTheme = () => (systemDark.matches ? "dark" : "light");

const showTheme = (theme) => {
  root.dataset.theme = theme;
  const label = theme === "dark" ? "Switch to light mode" : "Switch to dark mode";
  themeButton.setAttribute("aria-label", label);
  themeButton.title = label;
};
showTheme(root.dataset.theme);

themeButton.addEventListener("click", () => {
  const theme = root.dataset.theme === "dark" ? "light" : "dark";
  showTheme(theme);
  // Storage can be blocked, in which case the choice lasts for this page
  try {
    // Choosing the system's own theme goes back to following the system
    if (theme === systemTheme()) localStorage.removeItem("theme");
    else localStorage.setItem("theme", theme);
  } catch {}
});

systemDark.addEventListener("change", () => {
  let saved;
  try {
    saved = localStorage.getItem("theme");
  } catch {}
  if (!saved) showTheme(systemTheme());
});

// Version menu. Switching keeps the section you are on.
const versions = document.querySelector(".versions");
versions.addEventListener("toggle", () => {
  for (const link of versions.querySelectorAll("[data-same-page] a, a[aria-current]")) link.hash = location.hash;
});
document.addEventListener("click", (event) => {
  // Choosing the version you are on may only scroll, so that closes the menu too
  if (!versions.contains(event.target) || event.target.closest(".versions a")) versions.open = false;
});
versions.addEventListener("focusout", ({ relatedTarget }) => {
  if (relatedTarget && !versions.contains(relatedTarget)) versions.open = false;
});
versions.addEventListener("keydown", (event) => {
  if (event.key !== "Escape" || !versions.open) return;
  versions.open = false;
  versions.querySelector("summary").focus();
});

// Freezes every animation where it is, on this page and the next
const motionButton = document.querySelector(".motion");
if (motionButton) {
  const lessMotion = matchMedia("(prefers-reduced-motion: reduce)");
  const systemMotion = () => (lessMotion.matches ? "paused" : "playing");
  const showMotion = (motion) => {
    root.dataset.motion = motion;
    if (motion === "playing") delete root.dataset.still;
    const label = motion === "paused" ? "Play animations" : "Pause animations";
    motionButton.setAttribute("aria-label", label);
    motionButton.title = label;
  };
  showMotion(root.dataset.motion);

  motionButton.addEventListener("click", () => {
    const motion = root.dataset.motion === "paused" ? "playing" : "paused";
    showMotion(motion);
    try {
      // As with the theme, choosing the system's own setting goes back to following it
      if (motion === systemMotion()) localStorage.removeItem("motion");
      else localStorage.setItem("motion", motion);
    } catch {}
  });

  lessMotion.addEventListener("change", () => {
    let saved;
    try {
      saved = localStorage.getItem("motion");
    } catch {}
    if (!saved) showMotion(systemMotion());
  });
}

// Pauses each demo while it is out of view. Whole demos only, so the parts of one stay in step.
const demoSelector = ".demo, .race, .race-bar, [class$='-demo'], [class*='-demo ']";
const demoObserver = new IntersectionObserver((entries) => {
  for (const { target, isIntersecting } of entries) target.toggleAttribute("data-offscreen", !isIntersecting);
});
for (const demo of document.querySelectorAll(demoSelector)) {
  if (!demo.parentElement.closest(demoSelector)) demoObserver.observe(demo);
}

if (navigator.clipboard) {
  const addCopyButton = (host, source) => {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "copy";
    button.textContent = "Copy";
    button.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(source.textContent.trim());
        button.textContent = "Copied!";
        button.classList.add("copied");
      } catch {
        button.textContent = "Copy failed";
      }
      setTimeout(() => {
        button.textContent = "Copy";
        button.classList.remove("copied");
      }, 1600);
    });
    host.append(button);
  };

  // Command tables show the short form and copy a line ready for Terminal
  const fullLine = {
    open: (link) => `open "whichspace://${link}"`,
    osascript: (command) => `osascript -e 'tell application "WhichSpace" to ${command}'`,
  };
  for (const code of document.querySelectorAll("[data-command] td:first-child code")) {
    const command = code.textContent;
    const { command: form } = code.closest("[data-command]").dataset;
    const button = document.createElement("button");
    button.type = "button";
    button.className = "chip";
    button.title = "Copy";
    code.replaceWith(button);
    button.append(code);
    let timer;
    button.addEventListener("click", async () => {
      let message = "Copied!";
      try {
        await navigator.clipboard.writeText(fullLine[form](command));
      } catch {
        message = "Copy failed";
      }
      button.querySelector(".toast")?.remove();
      const toast = document.createElement("span");
      toast.className = "toast";
      toast.setAttribute("role", "status");
      toast.textContent = message;
      button.append(toast);
      clearTimeout(timer);
      timer = setTimeout(() => toast.remove(), 1400);
    });
  }

  for (const block of document.querySelectorAll(".code")) {
    addCopyButton(block, block.querySelector("code"));
  }
  for (const code of document.querySelectorAll("[data-copy]")) {
    addCopyButton(code.parentElement, code);
  }
}

// The demo's clock, in the visitor's own time format
const clock = document.querySelector(".clock");
if (clock) {
  const date = clock.querySelector(".date");
  const time = clock.querySelector(".time");
  const dateFormat = { weekday: "short", day: "numeric", month: "short" };
  // 01:25 on a 24-hour clock, 1:25 AM on a 12-hour one
  const { hour12 } = new Intl.DateTimeFormat(undefined, { hour: "numeric" }).resolvedOptions();
  const timeFormat = { hour: hour12 ? "numeric" : "2-digit", minute: "2-digit" };
  let timer;
  const tick = () => {
    const now = new Date();
    date.textContent = `${now.toLocaleDateString(undefined, dateFormat).replaceAll(",", "")} `;
    time.textContent = now.toLocaleTimeString(undefined, timeFormat);
    clearTimeout(timer);
    timer = setTimeout(tick, 60_000 - (now.getTime() % 60_000));
  };
  tick();
  // Browsers pause timers in background tabs and while the computer sleeps
  document.addEventListener("visibilitychange", () => {
    if (!document.hidden) tick();
  });

  const demo = clock.closest(".demo");
  new ResizeObserver(() => {
    if (clock.offsetWidth) demo.style.setProperty("--clock", `${clock.offsetWidth}px`);
  }).observe(clock);
}

// Drag a Space in the demo's menu bar to reorder it. The rules are the app's own, from SpaceReorder.swift.
const spaces = document.querySelector(".demo .spaces");
if (spaces) {
  const THRESHOLD = 6;
  // How far the pointer can drift out of the menu bar before the drag cancels. A finger drifts further than a mouse.
  const SLACK = 20;
  const TOUCH_SLACK = 100;
  let justDragged = false;
  let pending;

  // The hint above the menu bar has done its job, until the demo scrolls out of view
  const demo = spaces.closest(".demo");
  const hideHint = () => demo.classList.add("interacted");
  new IntersectionObserver((entries) => {
    if (entries.some(({ isIntersecting }) => !isIntersecting)) {
      demo.classList.remove("interacted");
      demo.classList.add("returned");
    }
    // A drag can carry on while the page scrolls
    if (entries.at(-1).isIntersecting && spaces.classList.contains("dragging")) hideHint();
  }).observe(demo);

  spaces.addEventListener("pointerdown", (down) => {
    justDragged = false;
    const held = down.target.closest(".tile");
    if (!held || down.button || !down.isPrimary || down.metaKey || down.ctrlKey || down.altKey || down.shiftKey) return;
    // A mouse and a finger can both be down, but only one of them drags
    if (spaces.classList.contains("dragging")) return;
    pending?.abort();
    const tiles = [...spaces.querySelectorAll(".tile")];
    const slots = tiles.map((tile) => tile.getBoundingClientRect());
    const bar = spaces.closest(".menubar").getBoundingClientRect();
    const gap = slots[1].left - slots[0].right;
    const from = tiles.indexOf(held);
    const slack = down.pointerType === "touch" ? TOUCH_SLACK : SLACK;
    // How far the Space can travel before it reaches either end
    const farLeft = slots[0].left - slots[from].left;
    const farRight = slots.at(-1).right - slots[from].right;
    const clamp = (value, low, high) => Math.min(Math.max(value, low), high);
    const listeners = new AbortController();
    pending = listeners;
    // Pressing a Space takes the focus away before the drop can give it back
    const focused = spaces.contains(document.activeElement) && document.activeElement;
    const { signal } = listeners;
    let dragging = false;
    let to = from;

    const move = ({ clientX, clientY }) => {
      const offset = clientX - down.clientX;
      if (!dragging) {
        if (Math.abs(offset) < THRESHOLD) return;
        dragging = true;
        hideHint();
        spaces.setPointerCapture(down.pointerId);
        spaces.classList.add("dragging");
        held.classList.add("held");
      }
      const inMenuBar = clientY >= bar.top - slack && clientY <= bar.bottom + slack;
      // Past either end still means the first or last Space
      if (!inMenuBar) to = from;
      // It can reach an end before the pointer does, if it was picked up by its edge
      else if (offset <= farLeft) to = 0;
      else if (offset >= farRight) to = slots.length - 1;
      else to = Math.max(0, slots.findLastIndex((slot) => clientX >= slot.left - gap / 2));
      tiles.forEach((tile, i) => {
        const aside = i > from && i <= to ? -1 : i < from && i >= to ? 1 : 0;
        tile.style.translate = `${aside * (slots[from].width + gap)}px`;
      });
      held.style.translate = `${clamp(offset, farLeft, farRight)}px`;
    };

    const finish = (target) => {
      listeners.abort();
      if (!dragging) return;
      const { left } = held.getBoundingClientRect();
      spaces.classList.remove("dragging");
      held.classList.remove("held");
      for (const tile of tiles) tile.style.translate = "";
      if (target !== from) {
        if (target > from) tiles[target].after(held);
        else tiles[target].before(held);
        // Numbers count from the left. Everything else stays with its Space.
        [...spaces.querySelectorAll(".tile")].forEach((tile, i) => {
          tile.querySelector(".number").textContent = i + 1;
          tile.querySelector("input").setAttribute("aria-label", `Space ${i + 1}, ${tile.querySelector(".label").textContent}`);
        });
      }
      if (focused) focused.focus({ preventScroll: true });
      if (root.dataset.motion !== "paused") {
        held.animate({ translate: [`${left - held.getBoundingClientRect().left}px`, "0px"] }, { duration: 140, easing: "ease-out" });
      }
      // Letting go also counts as a click, which would switch Space. Phones can send it late.
      justDragged = true;
      setTimeout(() => (justDragged = false), 400);
    };

    document.addEventListener("pointermove", (event) => event.pointerId === down.pointerId && move(event), { signal });
    document.addEventListener("pointerup", (event) => {
      if (event.pointerId !== down.pointerId) return;
      // Letting go counts where it happens, which can be past the last move
      if (dragging) move(event);
      finish(to);
    }, { signal });
    document.addEventListener("pointercancel", (event) => event.pointerId === down.pointerId && finish(from), { signal });
  });

  // Arrow keys count as clicks too
  spaces.addEventListener("click", (event) => (justDragged ? event.preventDefault() : hideHint()), { capture: true });
}

// Search. The index and MiniSearch, which does the matching, are fetched the first time it opens.
const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const searchDialog = document.querySelector(".search");
if (searchDialog?.showModal) {
  const field = searchDialog.querySelector("input");
  const list = searchDialog.querySelector("ul");
  const status = searchDialog.querySelector(".search-status");
  const opener = document.querySelector(".search-open");
  const LIMIT = 8;
  let entries;
  let engine;
  let active = -1;

  const load = async () => {
    const [{ default: MiniSearch }, response] = await Promise.all([import(searchDialog.dataset.engine), fetch(searchDialog.dataset.index)]);
    if (!response.ok) throw new Error(`Search index returned ${response.status}`);
    entries = await response.json();
    engine = new MiniSearch({
      idField: "url",
      fields: ["title", "guide", "words", "text"],
      storeFields: ["url", "page", "icon", "heading", "text", "rank"],
      // A guide's own entry has no heading, so its name is the title
      extractField: (entry, name) => (name === "title" ? entry.heading || entry.page : name === "guide" ? entry.heading && entry.page : entry[name]),
      searchOptions: {
        boost: { title: 6, guide: 3, words: 3 },
        prefix: true,
        // One wrong letter in a word of 4 to 7, two in a longer one
        fuzzy: (term) => term.length > 3 && 0.2,
        boostDocument: (url, term, { rank }) => rank,
      },
    });
    engine.addAll(entries);
  };

  // Every word has to match, unless nothing has them all
  const search = (query) => {
    let results = engine.search(query, { combineWith: "AND" });
    if (!results.length) results = engine.search(query);
    return results.slice(0, LIMIT);
  };

  // Puts matches in <mark>, building nodes so that no text is read as HTML
  const highlight = (text, pattern) => {
    const nodes = document.createDocumentFragment();
    let from = 0;
    for (const match of pattern ? text.matchAll(pattern) : []) {
      nodes.append(text.slice(from, match.index));
      const mark = document.createElement("mark");
      mark.textContent = match[0];
      nodes.append(mark);
      from = match.index + match[0].length;
    }
    nodes.append(text.slice(from));
    return nodes;
  };

  const guideIcon = (name) => {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("aria-hidden", "true");
    const use = document.createElementNS("http://www.w3.org/2000/svg", "use");
    use.setAttribute("href", `${searchDialog.dataset.icons}#${name}`);
    svg.append(use);
    return svg;
  };

  const excerpt = (text, pattern) => {
    const at = pattern ? text.search(pattern) : -1;
    const from = at > 50 ? text.indexOf(" ", at - 40) + 1 : 0;
    const part = text.slice(from, from + 150);
    return `${from ? "…" : ""}${from + 150 < text.length ? `${part.slice(0, part.lastIndexOf(" "))}…` : part}`;
  };

  const activate = (index) => {
    const options = [...list.children];
    active = options.length ? (index + options.length) % options.length : -1;
    options.forEach((option, i) => option.setAttribute("aria-selected", String(i === active)));
    if (active >= 0) {
      field.setAttribute("aria-activedescendant", options[active].id);
      options[active].scrollIntoView({ block: "nearest" });
    } else field.removeAttribute("aria-activedescendant");
  };

  const show = () => {
    if (!engine) return;
    const query = field.value.trim();
    const results = query ? search(query) : entries.filter((entry) => !entry.heading);
    list.replaceChildren(
      ...results.map((entry, i) => {
        // The whole words that matched, which may not be spelled as they were typed
        const pattern = entry.terms ? new RegExp(`(?<![\\p{L}\\p{N}])(?:${entry.terms.map(escapeRegExp).join("|")})(?![\\p{L}\\p{N}])`, "giu") : null;
        const option = document.createElement("li");
        option.id = `search-result-${i}`;
        option.setAttribute("role", "option");
        const link = document.createElement("a");
        link.href = entry.url;
        link.tabIndex = -1;
        const title = document.createElement("strong");
        title.append(highlight(entry.heading || entry.page, pattern));
        link.append(guideIcon(entry.icon), title);
        if (entry.heading) {
          const page = document.createElement("small");
          page.append(highlight(entry.page, pattern));
          link.append(page);
        }
        const text = document.createElement("span");
        // A title that matches says why the result is here, so its text can start from the beginning
        const first = pattern && new RegExp(pattern.source, "iu");
        text.append(highlight(excerpt(entry.text, first?.test(title.textContent) ? null : first), pattern));
        link.append(text);
        option.append(link);
        option.addEventListener("pointermove", () => active !== i && activate(i));
        return option;
      }),
    );
    field.setAttribute("aria-expanded", String(results.length > 0));
    status.textContent = results.length ? `${results.length} ${results.length === 1 ? "result" : "results"}` : `Nothing found for "${query}"`;
    status.classList.toggle("sr", results.length > 0);
    activate(0);
    list.scrollTop = 0;
  };

  const openSearch = async () => {
    if (searchDialog.open) return;
    searchDialog.showModal();
    field.select();
    try {
      if (!engine) await load();
      show();
    } catch {
      status.classList.remove("sr");
      status.textContent = "Search couldn't load. Check your connection and try again.";
    }
  };

  opener.addEventListener("click", openSearch);
  if (!/Mac|iPhone|iPad/.test(navigator.platform)) opener.querySelector("kbd").textContent = "Ctrl K";
  document.addEventListener("keydown", (event) => {
    const typing = event.target.closest?.("input:not([type=radio]), textarea, [contenteditable]");
    if ((event.metaKey || event.ctrlKey) && !event.altKey && !event.shiftKey && event.key.toLowerCase() === "k") {
      event.preventDefault();
      if (searchDialog.open) searchDialog.close();
      else openSearch();
    } else if (event.key === "/" && !typing && !event.metaKey && !event.ctrlKey && !event.altKey && !searchDialog.open) {
      event.preventDefault();
      openSearch();
    }
  });
  field.addEventListener("input", show);
  field.addEventListener("keydown", (event) => {
    if (event.isComposing) return;
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      activate(active + (event.key === "ArrowDown" ? 1 : -1));
    } else if (event.key === "Enter" && active >= 0) {
      event.preventDefault();
      list.children[active].firstElementChild.click();
    }
  });
  // A result on the page you are on only scrolls, so close the search too
  list.addEventListener("click", (event) => {
    if (event.target.closest("a") && !event.metaKey && !event.ctrlKey) searchDialog.close();
  });
  searchDialog.querySelector(".search-close").addEventListener("click", () => searchDialog.close());
  searchDialog.addEventListener("click", (event) => {
    if (event.target === searchDialog) searchDialog.close();
  });
}

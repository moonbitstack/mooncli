/* Shared site behaviour: day/night skin control, scrollbar visibility, selection
   guards, copy keys, API filter, and guide position marker. */
(function () {
  "use strict";

  var root = document.documentElement;
  var THEME_KEY = "mooncli-theme";
  var TZ_KEY = "mooncli-tz";
  var MODES = ["system", "light", "dark", "scheduled"];
  var media = window.matchMedia("(prefers-color-scheme: dark)");

  function readMode() {
    var m = null;
    try {
      m = sessionStorage.getItem(THEME_KEY);
    } catch (e) {
      m = null;
    }
    return MODES.indexOf(m) >= 0 ? m : "system";
  }

  function localTimezone() {
    try {
      return Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
    } catch (e) {
      return "UTC";
    }
  }

  function readTimezone() {
    var tz = null;
    try {
      tz = sessionStorage.getItem(TZ_KEY);
    } catch (e) {
      tz = null;
    }
    return tz || localTimezone();
  }

  function validTimezone(tz) {
    if (!tz || tz.length > 64 || tz.indexOf("/") < 0 && tz !== "UTC") {
      return false;
    }
    try {
      new Intl.DateTimeFormat("en-GB", { timeZone: tz }).format(new Date());
      return true;
    } catch (e) {
      return false;
    }
  }

  function hourIn(tz) {
    try {
      var text = new Intl.DateTimeFormat("en-GB", {
        timeZone: tz,
        hour: "2-digit",
        hourCycle: "h23"
      }).format(new Date());
      return parseInt(text, 10);
    } catch (e) {
      return new Date().getHours();
    }
  }

  function isDark(mode) {
    if (mode === "light") return false;
    if (mode === "dark") return true;
    if (mode === "scheduled") {
      var h = hourIn(readTimezone());
      return h < 7 || h >= 19;
    }
    return media.matches;
  }

  var readout = document.querySelector(".theme-readout");
  var drawer = document.getElementById("themeDrawer");
  var themeOpen = document.getElementById("themeOpen");
  var tzInput = document.getElementById("tzInput");
  var tzMsg = document.getElementById("tzMsg");

  function applyTheme() {
    var mode = readMode();
    var dark = isDark(mode);
    root.dataset.theme = dark ? "dark" : "light";
    root.dataset.themeMode = mode;
    var labels = {
      system: "AUTO",
      light: "DAY",
      dark: "NIGHT",
      scheduled: "SCHED"
    };
    if (readout) readout.textContent = labels[mode];
    if (themeOpen) {
      themeOpen.setAttribute(
        "aria-label",
        "Display panel, current mode " + labels[mode]
      );
    }
    var buttons = document.querySelectorAll(".mode-key");
    for (var i = 0; i < buttons.length; i++) {
      var b = buttons[i];
      b.setAttribute("aria-pressed", b.dataset.mode === mode ? "true" : "false");
    }
    if (tzInput && document.activeElement !== tzInput) {
      tzInput.value = readTimezone();
    }
  }

  function setMode(mode) {
    if (MODES.indexOf(mode) < 0) return;
    try {
      sessionStorage.setItem(THEME_KEY, mode);
    } catch (e) {
      /* storage unavailable: the current page still applies the mode */
    }
    applyTheme();
    updateTimezoneMessage();
  }

  function updateTimezoneMessage() {
    if (!tzMsg || !tzInput) return;
    var value = tzInput.value.trim();
    if (!value) {
      tzMsg.textContent = "";
      tzInput.removeAttribute("aria-invalid");
      return;
    }
    if (!validTimezone(value)) {
      tzMsg.textContent = "Unknown IANA time zone. Try Asia/Tokyo or Europe/Berlin.";
      tzInput.setAttribute("aria-invalid", "true");
      return;
    }
    tzInput.removeAttribute("aria-invalid");
    if (readMode() === "scheduled") {
      var h = hourIn(value);
      var pad = h < 10 ? "0" + h : String(h);
      tzMsg.textContent = "Local clock " + pad + ":00; day skin from 07:00 to 19:00.";
    } else {
      tzMsg.textContent = "";
    }
  }

  if (themeOpen && drawer) {
    themeOpen.addEventListener("click", function () {
      var open = drawer.hidden;
      drawer.hidden = !open;
      themeOpen.setAttribute("aria-expanded", open ? "true" : "false");
      if (open) {
        updateTimezoneMessage();
      }
    });
    document.addEventListener("click", function (ev) {
      if (drawer.hidden) return;
      var t = ev.target;
      if (themeOpen.contains(t) || drawer.contains(t)) return;
      drawer.hidden = true;
      themeOpen.setAttribute("aria-expanded", "false");
    });
    document.addEventListener("keydown", function (ev) {
      if (ev.key === "Escape" && !drawer.hidden) {
        drawer.hidden = true;
        themeOpen.setAttribute("aria-expanded", "false");
        themeOpen.focus();
      }
    });
  }

  var modeButtons = document.querySelectorAll(".mode-key");
  for (var m = 0; m < modeButtons.length; m++) {
    modeButtons[m].addEventListener("click", function (ev) {
      setMode(ev.currentTarget.dataset.mode);
    });
  }

  if (tzInput) {
    tzInput.addEventListener("input", function () {
      var value = tzInput.value.trim();
      if (!validTimezone(value)) {
        if (tzMsg) {
          tzMsg.textContent = "Unknown IANA time zone. Try Asia/Tokyo or Europe/Berlin.";
        }
        tzInput.setAttribute("aria-invalid", "true");
        return;
      }
      try {
        sessionStorage.setItem(TZ_KEY, value);
      } catch (e) {
        /* ignore storage errors */
      }
      tzInput.removeAttribute("aria-invalid");
      updateTimezoneMessage();
      applyTheme();
    });
    tzInput.addEventListener("blur", function () {
      if (tzInput.value.trim() === "") {
        tzInput.value = readTimezone();
        updateTimezoneMessage();
      }
    });
  }

  if (media.addEventListener) {
    media.addEventListener("change", function () {
      if (readMode() === "system") applyTheme();
    });
  } else if (media.addListener) {
    media.addListener(function () {
      if (readMode() === "system") applyTheme();
    });
  }

  applyTheme();
  updateTimezoneMessage();
  window.setInterval(function () {
    if (readMode() === "scheduled") applyTheme();
  }, 30000);

  /* Page scrollbar: hide the thumb while the page is at the top. */
  var markAtTop = function () {
    root.classList.toggle("at-top", window.scrollY === 0);
  };
  window.addEventListener("scroll", markAtTop, { passive: true });
  markAtTop();

  /* Selection and drag guards for non-interactive content. */
  function isEditable(node) {
    if (!node || node.nodeType !== 1) return false;
    var tag = node.tagName;
    return (
      tag === "INPUT" ||
      tag === "TEXTAREA" ||
      tag === "SELECT" ||
      node.isContentEditable
    );
  }

  document.addEventListener(
    "dragstart",
    function (ev) {
      var t = ev.target;
      if (t && t.nodeType === 1 && isEditable(t)) return;
      ev.preventDefault();
    },
    true
  );

  document.addEventListener("keydown", function (ev) {
    var key = (ev.key || "").toLowerCase();
    if (!(ev.ctrlKey || ev.metaKey) || key !== "a" || ev.altKey) return;
    if (isEditable(ev.target)) return;
    ev.preventDefault();
    var sel = window.getSelection ? window.getSelection() : null;
    if (!sel) return;
    var anchor = sel.anchorNode;
    var el = anchor
      ? anchor.nodeType === 1
        ? anchor
        : anchor.parentElement
      : null;
    var pre = el && el.closest ? el.closest("pre") : null;
    if (!pre && ev.target && ev.target.closest) {
      pre = ev.target.closest("pre");
    }
    if (pre) {
      var range = document.createRange();
      range.selectNodeContents(pre);
      sel.removeAllRanges();
      sel.addRange(range);
    }
  });

  /* Copy keys for code screens. */
  function copyText(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      return navigator.clipboard.writeText(text);
    }
    return new Promise(function (resolve, reject) {
      var area = document.createElement("textarea");
      area.value = text;
      area.setAttribute("readonly", "");
      area.style.position = "fixed";
      area.style.left = "-9999px";
      document.body.appendChild(area);
      area.select();
      try {
        document.execCommand("copy");
        resolve();
      } catch (err) {
        reject(err);
      }
      document.body.removeChild(area);
    });
  }

  document.addEventListener("click", function (ev) {
    var target = ev.target;
    if (!target || !target.closest) return;
    var key = target.closest(".copy-key");
    if (!key) return;
    var selector = key.getAttribute("data-copy");
    var source = selector ? document.querySelector(selector) : null;
    if (!source) return;
    var text = source.tagName === "PRE" ? source.textContent : source.value || source.textContent;
    var original = key.textContent;
    copyText(text || "")
      .then(function () {
        key.textContent = "COPIED";
        window.setTimeout(function () {
          key.textContent = original;
        }, 1400);
      })
      .catch(function () {
        key.textContent = "SELECT";
        window.setTimeout(function () {
          key.textContent = original;
        }, 1400);
      });
  });

  /* API reference filter. */
  var filter = document.getElementById("apiFilter");
  if (filter) {
    var items = Array.prototype.slice.call(document.querySelectorAll(".api-item"));
    var count = document.getElementById("apiCount");
    var empty = document.getElementById("apiEmpty");
    var total = count ? count.getAttribute("data-total") || String(items.length) : String(items.length);
    var runFilter = function () {
      var q = filter.value.trim().toLowerCase();
      var shown = 0;
      for (var i = 0; i < items.length; i++) {
        var item = items[i];
        var hay = (item.getAttribute("data-search") || item.textContent || "").toLowerCase();
        var match = !q || hay.indexOf(q) >= 0;
        item.hidden = !match;
        if (match) shown++;
      }
      if (count) count.textContent = q ? shown + " / " + total : total;
      if (empty) empty.hidden = shown !== 0;
      var labels = document.querySelectorAll(".api-section-label");
      for (var j = 0; j < labels.length; j++) {
        var list = labels[j].nextElementSibling;
        if (!list) continue;
        var visible = list.querySelector(".api-item:not([hidden])");
        labels[j].hidden = !visible;
      }
    };
    filter.addEventListener("input", runFilter);
    runFilter();
  }

  /* Guide position marker. */
  var sideLinks = Array.prototype.slice.call(
    document.querySelectorAll(".guide-side a[href^='#']")
  );
  if (sideLinks.length && "IntersectionObserver" in window) {
    var map = {};
    var targets = [];
    sideLinks.forEach(function (a) {
      var id = a.getAttribute("href").slice(1);
      var sec = document.getElementById(id);
      if (sec) {
        map[id] = a;
        targets.push(sec);
      }
    });
    var clear = function () {
      sideLinks.forEach(function (a) {
        a.classList.remove("is-current");
      });
    };
    var observer = new IntersectionObserver(
      function (entries) {
        entries.forEach(function (entry) {
          if (entry.isIntersecting) {
            clear();
            var link = map[entry.target.id];
            if (link) link.classList.add("is-current");
          }
        });
      },
      { rootMargin: "-20% 0px -65% 0px", threshold: 0 }
    );
    targets.forEach(function (t) {
      observer.observe(t);
    });
  }
})();

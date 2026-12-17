/* Live patchbay: calls the JavaScript build of mooncli for every result on the
   page. The engine (docs/engine/mooncli.js) is compiled from src/examples/browser. */
(function () {
  "use strict";

  var LAYER_ORDER = ["Cli", "Env", "Config", "Preset"];

  var engine = null;
  var spec = null;
  var completions = null;

  var badge = document.getElementById("engineBadge");
  var badgeText = document.getElementById("engineBadgeText");
  var warning = document.getElementById("engineWarning");
  var cliInput = document.getElementById("cliLine");
  var envInput = document.getElementById("envText");
  var configInput = document.getElementById("configText");
  var resolvedList = document.getElementById("resolvedList");
  var layerSlots = document.querySelectorAll(".layer-slot");
  var diagStatus = document.getElementById("diagStatus");
  var diagBody = document.getElementById("diagBody");
  var errorBody = document.getElementById("errorBody");
  var treeRoot = document.getElementById("treeRoot");
  var completionCode = document.getElementById("completionCode");
  var completionMeta = document.getElementById("completionMeta");
  var completionTabs = document.querySelectorAll(".shell-tab");
  var activeShell = "bash";

  function el(tag, cls, text) {
    var node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text !== undefined && text !== null) node.textContent = String(text);
    return node;
  }

  function clear(node) {
    while (node.firstChild) node.removeChild(node.firstChild);
  }

  function parseJson(value) {
    return JSON.parse(value);
  }

  function findSpec(parent, name) {
    if (!parent) return null;
    var subs = parent.subcommands || [];
    for (var i = 0; i < subs.length; i++) {
      if (subs[i].name === name) return subs[i];
    }
    return null;
  }

  function syntaxOf(kind, item) {
    if (kind === "flag") {
      var parts = [];
      if (item.short) parts.push("-" + item.short);
      if (item.long) parts.push("--" + item.long);
      return parts.join(" / ") || item.name;
    }
    if (kind === "opt") {
      var label = item.long ? "--" + item.long : item.short ? "-" + item.short : item.name;
      if (item.long && item.short) label = "-" + item.short + ", --" + item.long;
      return label + (item.multiple ? " <" + item.name + ">..." : " <" + item.name + ">");
    }
    return "<" + item.name + ">" + (item.multiple ? "..." : "");
  }

  function lookupItem(node, kind, name) {
    var list = node[kind === "arg" ? "positionals" : kind === "flag" ? "flags" : "options"] || [];
    for (var i = 0; i < list.length; i++) {
      if (list[i].name === name) return list[i];
    }
    return null;
  }

  function keyLabel(node, kind, name) {
    var item = lookupItem(node, kind, name);
    if (!item) return name;
    var text = syntaxOf(kind, item);
    return text.replace(/<\${?name}>?/, "<" + name + ">");
  }

  function layerCounts(resolved, counts) {
    if (!resolved) return;
    function add(list) {
      for (var i = 0; i < list.length; i++) {
        var item = list[i];
        if (item.layer) {
          counts[item.layer] = (counts[item.layer] || 0) + 1;
        }
      }
    }
    add(resolved.flags || []);
    add(resolved.options || []);
    add(resolved.positionals || []);
    if (resolved.subcommand && resolved.subcommand.resolved) {
      layerCounts(resolved.subcommand.resolved, counts);
    }
  }

  function collectRows(node, resolved) {
    var rows = [];
    if (!resolved) return rows;
    var flags = resolved.flags || [];
    for (var i = 0; i < flags.length; i++) {
      var f = flags[i];
      var value = f.value ? "true" : "false";
      if (f.count > 0) value += " ×" + f.count;
      rows.push({
        kind: "flag",
        label: keyLabel(node, "flag", f.name),
        value: value,
        layer: f.layer
      });
    }
    var opts = resolved.options || [];
    for (var j = 0; j < opts.length; j++) {
      var o = opts[j];
      if (!o.layer) continue;
      rows.push({
        kind: "opt",
        label: keyLabel(node, "opt", o.name),
        value: (o.values || []).join(" · ") || "—",
        layer: o.layer
      });
    }
    var args = resolved.positionals || [];
    for (var k = 0; k < args.length; k++) {
      var a = args[k];
      if (!a.layer) continue;
      rows.push({
        kind: "arg",
        label: keyLabel(node, "arg", a.name),
        value: (a.values || []).join(" · ") || "—",
        layer: a.layer
      });
    }
    return rows;
  }

  function appendResolvedRows(node, resolved, heading) {
    var rows = collectRows(node, resolved);
    if (!rows.length) return 0;
    var group = el("div", "resolved-group", heading);
    resolvedList.appendChild(group);
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i];
      var row = el("div", "res-row");
      row.appendChild(el("span", "res-key", r.label));
      row.appendChild(el("span", "res-val", r.value));
      var chip = el("span", "layer-chip", r.layer || "—");
      chip.setAttribute("data-layer", r.layer || "");
      if (!r.layer) chip.classList.add("is-none");
      row.appendChild(chip);
      resolvedList.appendChild(row);
    }
    return rows.length;
  }

  function renderResolved(result) {
    clear(resolvedList);
    if (result.kind !== "run") {
      var row = el("div", "res-row");
      row.appendChild(el("span", "res-key", "No Run outcome: " + result.kind));
      row.appendChild(el("span", "res-val", "—"));
      var chip = el("span", "layer-chip is-none", "IDLE");
      row.appendChild(chip);
      resolvedList.appendChild(row);
      return;
    }
    var resolved = result.resolved;
    appendResolvedRows(spec, resolved, "ROOT · " + spec.name);
    if (resolved.subcommand) {
      var sub = findSpec(spec, resolved.subcommand.name);
      appendResolvedRows(
        sub || spec,
        resolved.subcommand.resolved,
        "SUBCOMMAND · " + resolved.subcommand.name
      );
    }
  }

  function setLayerActivity(result) {
    var counts = {};
    if (result.kind === "run") layerCounts(result.resolved, counts);
    for (var i = 0; i < layerSlots.length; i++) {
      var slot = layerSlots[i];
      var layer = slot.getAttribute("data-layer");
      var map = { preset: "Preset", config: "Config", env: "Env", cli: "Cli" };
      var key = map[layer];
      var n = counts[key] || 0;
      slot.classList.toggle("is-active", n > 0);
      var countNode = slot.querySelector("small");
      if (countNode) countNode.textContent = n > 0 ? n + " keys" : "idle";
    }
    var cables = document.querySelectorAll(".bus-cable");
    for (var c = 0; c < cables.length; c++) {
      var cable = cables[c];
      var cl = cable.getAttribute("data-layer");
      var mk = { preset: "Preset", config: "Config", env: "Env", cli: "Cli" }[cl];
      cable.classList.toggle("is-live", (counts[mk] || 0) > 0);
    }
    return counts;
  }

  function summaryText(counts) {
    var parts = [];
    for (var i = 0; i < LAYER_ORDER.length; i++) {
      var layer = LAYER_ORDER[i];
      if (counts[layer]) parts.push(layer.toLowerCase() + " " + counts[layer]);
    }
    return parts.length ? parts.join(" · ") : "no active keys";
  }

  function renderDiagnostics(result, counts) {
    clear(diagBody);
    clear(errorBody);
    errorBody.hidden = true;
    if (result.kind === "run") {
      diagStatus.setAttribute("data-kind", "run");
      diagStatus.lastElementChild.textContent = "RESOLVED";
      addDiagRow("OUTCOME", "Run(Resolved)");
      addDiagRow("COMMAND", result.argv.length ? result.argv.join(" ") : "(empty)");
      addDiagRow("ACTIVE", summaryText(counts));
      addDiagRow(
        "SUBCOMMAND",
        result.resolved.subcommand ? result.resolved.subcommand.name : "none"
      );
      return;
    }
    if (result.kind === "help") {
      diagStatus.setAttribute("data-kind", "help");
      diagStatus.lastElementChild.textContent = "HELP";
      var pre = el("pre", "help-pre");
      var lines = String(result.help || "").split("\n");
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        var span = el("span");
        if (/^Usage:/.test(line)) {
          span.className = "usage";
          span.textContent = line;
        } else if (/^[A-Z][A-Za-z ]+:$/.test(line.trim()) && line === line.trim()) {
          span.className = "hh";
          span.textContent = line;
        } else if (/^\s+-/.test(line)) {
          var match = line.match(/^(\s*\S.*?)(\s{2,})(.*)$/);
          if (match) {
            span.appendChild(el("span", "flag", match[1]));
            span.appendChild(document.createTextNode(match[2] + match[3]));
          } else {
            span.textContent = line;
          }
        } else {
          span.textContent = line;
        }
        pre.appendChild(span);
        if (i < lines.length - 1) pre.appendChild(document.createTextNode("\n"));
      }
      diagBody.appendChild(pre);
      return;
    }
    if (result.kind === "version") {
      diagStatus.setAttribute("data-kind", "version");
      diagStatus.lastElementChild.textContent = "VERSION";
      addDiagRow("OUTCOME", "Version");
      addDiagRow("VERSION", String(result.version || "").trim());
      return;
    }
    var err = result.error || {};
    diagStatus.setAttribute("data-kind", "error");
    diagStatus.lastElementChild.textContent = "REFUSED · " + (err.code || "Refused");
    errorBody.hidden = false;
    addErrorRow("CODE", err.code || "Refused");
    addErrorRow("MESSAGE", err.message || "", true);
    if (err.key) addErrorRow("KEY", err.key);
    if (err.expected) addErrorRow("EXPECTED", err.expected);
    if (err.got !== undefined && err.got !== null) addErrorRow("GOT", String(err.got), true);
    if (err.hint) {
      var hint = el("div", "hint");
      hint.textContent = "HINT · " + err.hint;
      errorBody.appendChild(hint);
    }
  }

  function addDiagRow(label, value, bad) {
    var row = el("div", "row");
    row.appendChild(el("div", "k", label));
    var v = el("div", "v" + (bad ? " bad" : ""), value);
    row.appendChild(v);
    diagBody.appendChild(row);
  }

  function addErrorRow(label, value, bad) {
    var row = el("div", "row");
    row.appendChild(el("div", "k", label));
    var v = el("div", "v" + (bad ? " bad" : ""), value);
    row.appendChild(v);
    errorBody.appendChild(row);
  }

  function markTree(nodeName) {
    var nodes = document.querySelectorAll(".tree-node");
    for (var i = 0; i < nodes.length; i++) {
      nodes[i].classList.toggle(
        "is-active",
        nodeName !== null && nodes[i].getAttribute("data-node") === nodeName
      );
    }
  }

  function renderTree() {
    clear(treeRoot);
    treeRoot.appendChild(buildNode(spec, true));
    markTree(null);
  }

  function metaFor(kind, item) {
    var bits = [];
    if (item.about) bits.push(item.about);
    if (item.env) bits.push("env " + item.env);
    if (item.config_key) bits.push("config " + item.config_key);
    if (item.default_val !== undefined && item.default_val !== null && item.default_val !== "") {
      bits.push("default " + item.default_val);
    }
    if (item.required) bits.push("required");
    if (item.multiple) bits.push("multiple");
    if (item.count) bits.push("count");
    if (item.global) bits.push("global");
    return bits.join(" · ");
  }

  function chip(kind, item) {
    var node = el("span", "tree-chip " + kind);
    node.appendChild(el("b", null, syntaxOf(kind, item)));
    var meta = metaFor(kind, item);
    if (meta) node.appendChild(document.createTextNode(" · " + meta));
    return node;
  }

  function buildNode(node, isRoot) {
    var box = el("div", "tree-node");
    box.setAttribute("data-node", node.name);
    var cmd = el("div", "tree-cmd");
    cmd.appendChild(el("b", null, isRoot ? node.name : node.name + " [sub]" ));
    if (node.version) cmd.appendChild(el("span", null, "v" + node.version));
    if (node.about) cmd.appendChild(el("span", null, "— " + node.about));
    box.appendChild(cmd);

    var chips = el("div", "tree-chips");
    var flags = node.flags || [];
    for (var i = 0; i < flags.length; i++) chips.appendChild(chip("flag", flags[i]));
    var opts = node.options || [];
    for (var j = 0; j < opts.length; j++) chips.appendChild(chip("opt", opts[j]));
    var args = node.positionals || [];
    for (var k = 0; k < args.length; k++) chips.appendChild(chip("arg", args[k]));
    if (chips.childNodes.length) box.appendChild(chips);

    var subs = node.subcommands || [];
    if (subs.length) {
      var kids = el("div", "tree-kids");
      for (var s = 0; s < subs.length; s++) kids.appendChild(buildNode(subs[s], false));
      box.appendChild(kids);
    }
    return box;
  }

  function update() {
    if (!engine || !spec) return;
    var result;
    try {
      result = parseJson(engine.cli_parse(cliInput.value, envInput.value, configInput.value));
    } catch (err) {
      clear(resolvedList);
      clear(diagBody);
      errorBody.hidden = true;
      diagStatus.setAttribute("data-kind", "error");
      diagStatus.lastElementChild.textContent = "ENGINE ERROR";
      addDiagRow("MESSAGE", String(err && err.message ? err.message : err), true);
      return;
    }
    var counts = setLayerActivity(result);
    renderResolved(result);
    renderDiagnostics(result, counts);
    var active = result.kind === "run" && result.resolved.subcommand
      ? result.resolved.subcommand.name
      : null;
    markTree(active);
  }

  function renderCompletion() {
    if (!completions) return;
    var text = completions[activeShell] || "";
    completionCode.textContent = text;
    var lines = text ? text.split("\n").length - 1 : 0;
    completionMeta.textContent = activeShell + " · " + lines + " lines · " + text.length + " chars";
    for (var i = 0; i < completionTabs.length; i++) {
      var tab = completionTabs[i];
      var on = tab.getAttribute("data-shell") === activeShell;
      tab.setAttribute("aria-selected", on ? "true" : "false");
    }
  }

  function bindSamples() {
    var buttons = document.querySelectorAll(".sample-key");
    for (var i = 0; i < buttons.length; i++) {
      buttons[i].addEventListener("click", function (ev) {
        var b = ev.currentTarget;
        cliInput.value = b.getAttribute("data-cmd") || "";
        envInput.value = b.getAttribute("data-env") || "";
        configInput.value = b.getAttribute("data-config") || "";
        update();
        cliInput.focus();
      });
    }
    var inputs = [cliInput, envInput, configInput];
    for (var k = 0; k < inputs.length; k++) {
      inputs[k].addEventListener("input", update);
    }
    for (var t = 0; t < completionTabs.length; t++) {
      completionTabs[t].addEventListener("click", function (ev) {
        activeShell = ev.currentTarget.getAttribute("data-shell") || "bash";
        renderCompletion();
      });
    }
  }

  function boot() {
    var moduleUrl = new URL("../engine/mooncli.js", import.meta.url).href;
    import(moduleUrl)
      .then(function (mod) {
        engine = mod;
        spec = parseJson(mod.cli_spec("")).spec;
        completions = parseJson(mod.cli_completions(""));
        badge.classList.remove("is-off");
        badgeText.textContent = "ENGINE ONLINE · JS BUILD";
        warning.hidden = true;
        renderTree();
        bindSamples();
        renderCompletion();
        update();
      })
      .catch(function (err) {
        badge.classList.add("is-off");
        badgeText.textContent = "ENGINE OFFLINE";
        warning.hidden = false;
        warning.textContent =
          "The live engine has not been built yet.\n" +
          "Run: moon build --target js --release src/examples/browser\n" +
          "Then copy _build/js/release/build/examples/browser/browser.js to docs/engine/mooncli.js.\n" +
          "(" + String(err && err.message ? err.message : err) + ")";
        clear(resolvedList);
        resolvedList.appendChild(el("div", "res-row", "Engine module not loaded."));
        clear(diagBody);
        diagStatus.setAttribute("data-kind", "version");
        diagStatus.lastElementChild.textContent = "STANDBY";
        addDiagRow("STATUS", "Waiting for docs/engine/mooncli.js");
      });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot);
  } else {
    boot();
  }
})();

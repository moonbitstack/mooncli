/* Apply the stored display mode before first paint so the day/night skin never flashes. */
(function () {
  var root = document.documentElement;
  var mode = "system";
  try {
    mode = sessionStorage.getItem("mooncli-theme") || "system";
  } catch (e) {
    mode = "system";
  }
  var dark = false;
  if (mode === "dark") {
    dark = true;
  } else if (mode === "light") {
    dark = false;
  } else if (mode === "scheduled") {
    try {
      var tz =
        sessionStorage.getItem("mooncli-tz") ||
        Intl.DateTimeFormat().resolvedOptions().timeZone ||
        "UTC";
      var hour = Number(
        new Intl.DateTimeFormat("en-GB", {
          timeZone: tz,
          hour: "2-digit",
          hourCycle: "h23"
        }).format(new Date())
      );
      dark = hour < 7 || hour >= 19;
    } catch (e) {
      dark = window.matchMedia("(prefers-color-scheme: dark)").matches;
    }
  } else {
    dark = window.matchMedia("(prefers-color-scheme: dark)").matches;
  }
  root.dataset.theme = dark ? "dark" : "light";
})();

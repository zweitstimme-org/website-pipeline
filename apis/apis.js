document.addEventListener("DOMContentLoaded", function () {
  document.documentElement.classList.add("apis-js");

  document.addEventListener("click", function (event) {
    var target = event.target;
    if (!target || !target.closest) return;

    var tab = target.closest(".apis-switch [data-apis-panel]");
    if (tab) {
      var id = tab.getAttribute("data-apis-panel");
      var tabs = document.querySelectorAll(".apis-switch [data-apis-panel]");
      var panels = document.querySelectorAll(".apis-panel");
      var i;
      for (i = 0; i < tabs.length; i++) {
        var on = tabs[i].getAttribute("data-apis-panel") === id;
        tabs[i].classList.toggle("is-active", on);
        tabs[i].setAttribute("aria-selected", on ? "true" : "false");
      }
      for (i = 0; i < panels.length; i++) {
        panels[i].classList.toggle("is-active", panels[i].getAttribute("data-apis-panel") === id);
      }
      return;
    }

    var button = target.closest("[data-copy]");
    if (!button) return;
    var text = button.getAttribute("data-copy");
    var clipboard = navigator.clipboard;
    if (!text || !clipboard || typeof clipboard.writeText !== "function") return;

    clipboard.writeText(text).then(function () {
      if (!button.getAttribute("data-label")) {
        button.setAttribute("data-label", button.textContent);
      }
      button.textContent = "Kopiert";
      if (button._apisCopyTimer) window.clearTimeout(button._apisCopyTimer);
      button._apisCopyTimer = window.setTimeout(function () {
        button.textContent = button.getAttribute("data-label") || "Kopieren";
        button._apisCopyTimer = 0;
      }, 1600);
    }, function () {});
  });
});

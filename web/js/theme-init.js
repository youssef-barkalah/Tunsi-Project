// Runs before first paint (classic script, CSP-safe) to avoid a theme flash.
(function () {
  try {
    var t = localStorage.getItem('tunsi.theme');
    if (t === 'light' || t === 'dark') document.documentElement.setAttribute('data-theme', t);
  } catch (e) { /* storage unavailable: fall back to system preference */ }
})();

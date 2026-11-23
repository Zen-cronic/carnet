// Plays each mark (blue ink strike, highlighter, bars, mascot hop) once when it comes into view.
// Without this script, or with Reduce Motion on, everything is shown in its finished state.
(function () {
  var items = document.querySelectorAll('[data-reveal]');
  if (!('IntersectionObserver' in window)) {
    items.forEach(function (el) { el.classList.add('in'); });
    return;
  }
  var io = new IntersectionObserver(function (entries) {
    entries.forEach(function (e) {
      if (e.isIntersecting) { e.target.classList.add('in'); io.unobserve(e.target); }
    });
  }, { threshold: 0.5 });
  items.forEach(function (el) { io.observe(el); });
})();

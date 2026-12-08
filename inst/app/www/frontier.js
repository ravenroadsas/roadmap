/* Frontier view: a click on a point or a row sets the selected combination. */
document.addEventListener('click', function (ev) {
  var t = ev.target.closest && ev.target.closest('.fr-root [data-pick]');
  if (!t || !window.Shiny) return;
  var box = t.closest('[data-input]');
  Shiny.setInputValue(box.dataset.input, t.dataset.pick, { priority: 'event' });
});

/* Scenario view: show only the maturity targets of one process owner. */
$(document).on('change', 'select[id$="-owner"]', function(){
  const o=this.value, box=$(this).closest('.levers');
  box.find('.mat').each(function(){ this.style.display = (!o || this.dataset.owner===o) ? '' : 'none' });
});

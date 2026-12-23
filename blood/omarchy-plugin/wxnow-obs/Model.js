// Pure helpers for the wxnow bar widget. No Qt imports — unit-testable logic only.
function pillLabel(snap) {
  if (!snap || !snap.observations || snap.observations.length === 0) return "wx —"
  var p = primary(snap)
  if (!p || p.temperature_c === null || p.temperature_c === undefined) return "wx —"
  var st = p.station ? p.station.id : p.source_label
  return tempShort(p.temperature_c) + " " + st + ageSuffix(p, snap)
}

function primary(snap) {
  if (!snap) return null
  for (var i = 0; i < snap.observations.length; i++) {
    if (snap.primary_id && snap.observations[i].source_id === snap.primary_id)
      return snap.observations[i]
  }
  for (var j = 0; j < snap.observations.length; j++) {
    if (snap.observations[j].temperature_c !== null && snap.observations[j].temperature_c !== undefined)
      return snap.observations[j]
  }
  return snap.observations[0] || null
}

function tempShort(c) {
  if (c === null || c === undefined) return "—"
  return Math.round(c * 9 / 5 + 32) + "°F"
}

function ageSuffix(obs, snap) {
  var mins = ageMinutes(obs, snap)
  if (mins === null) return ""
  if (mins < 1) return " now"
  if (mins < 60) return " " + Math.round(mins) + "m"
  return " " + Math.floor(mins / 60) + "h" + Math.round(mins % 60) + "m"
}

function ageMinutes(obs, snap) {
  try {
    var at = obs.observed_at || (snap ? snap.fetched_at : null)
    if (!at) return null
    var t = Date.parse(at)
    if (isNaN(t)) return null
    return (Date.now() - t) / 60000
  } catch (e) { return null }
}

function conflictLine(snap) {
  if (!snap || !snap.spreads) return ""
  var bits = []
  for (var i = 0; i < snap.spreads.length; i++) {
    var s = snap.spreads[i]
    if (s.conflict) bits.push(s.field + " Δ" + Number(s.spread).toFixed(1) + s.unit)
  }
  return bits.join(" · ")
}

# wxnow (Blood)

A [Blood](https://blood-lang.org) reimplementation of wxnow — a terminal
*instrument panel* for the atmosphere as it is. Multiple sources,
station-honest, **zero forecast**. Product rules are unchanged from the
Python build (see `../AGENTS.md`): observations over models, disagreement
shown never averaged, freshness first-class, no silent IP fallback, no
station substitution beyond 40/80 km without saying so.

> Blood is early pre-alpha (0.0.19). Its TLS implementation is unaudited —
> upstream says do not use it in production. This port inherits that caveat.

The Python implementation in `../src/wxnow/` is the reference; this
directory is a self-contained Blood package that aims at full parity
(including the TUI) with a shared on-disk cache.

## Build & run

```bash
cd blood
blood pkg fetch          # once: http, http.tls, tui (+terminal) deps
blood check && blood test
blood build -o ./wxnow-blood

./wxnow-blood            # TUI on a tty (default), card otherwise
./wxnow-blood --json KTUL
./wxnow-blood --card --units imperial "Tulsa, OK"
./wxnow-blood --one-line KTUL
./wxnow-blood --metar KTUL
./wxnow-blood --metrics KTUL
./wxnow-blood --compare KTUL,KBOS
./wxnow-blood --mosaic KTUL,KBOS
./wxnow-blood --watch --json KTUL        # reprints on observation change
```

Needs Blood 0.0.19 (`~/.blood/bin/blood`) and the `http` / `http.tls` /
`tui` packages locked in `package.lock`. Config is the same file as
Python (`~/.config/wxnow/config.toml`, or `WXNOW_CONFIG`), parsed by a
small TOML subset reader covering `[general]` (units/contact/
refresh_secs/reduced_motion), `[location]`, `[sources]` (primary,
enabled, fill, keys), `[display]` (theme/hero/preset/line/show_raw),
`[notify]`, plus the `WXNOW_UNITS`, `WXNOW_THEME`, `WXNOW_PRIMARY`,
`WXNOW_CONTACT` and `WXNOW_<KEY>_KEY` env overrides. `save_config`
rewrites the file from the known fields exactly like Python (unknown
keys are dropped, same as the Python build).

## Layout

```
core.blood     models, units, derived meteorology (wet-bulb, heat index,
               wind chill, solar position), formatting, WMO/METAR wx English
metar.blood    METAR/SPECI decoder (wind, vis, clouds, temp/dew, SLP, T-group)
cache.blood    HTTP + disk cache in the Python build's exact on-disk
               format ({sha256(url)}.json + .bin/.meta.json sidecars under
               ~/.cache/wxnow/http): TTLs, ETag/304, stale-on-error with
               the "stale cache" flag, secret-URL bypass, prune (7d/500),
               byte cache, and execute_all batch fetches with explicit
               per-request timeouts (5s connect / 12s total, like Python)
fetch.blood    config, geo resolution, the original five sources, engine
               (primary pick, per-field spreads, distant-station warnings)
sources.blood  SIGMET/G-AIRMET hazards, NOAA tides, NDBC buoy, EPA AirNow,
               Xweather lightning, RainViewer radar (PNG decode via
               std.compress inflate, sampled-row grid), pin UTC-offset probe
notify.blood   --watch threshold trips (gust/AQI/alert severity/lightning)
               deduped per pin in the shared notify_state.json, emitted
               via notify-send with a NOTIFY stdout fallback
render.blood   JSON snapshot contract, card (ANSI color + width + preset
               gauge order + pin time zone clock), one-line, metrics,
               compare, mosaic, and the source-matrix text builder
tui.blood      pkg/tui full-screen console: console/matrix/search+picker/
               pins/mosaic/alerts/help/explain/stations/radar-loop screens,
               async fetches on a worker task over request/result channels
main.blood     CLI parsing/validation, load phase (argv/config/tty/env,
               NWS contact prompt) split from the Tasks phase, skin dispatch
```

Canonical units in memory are SI (°C, m/s, hPa, m, mm, %); conversion
happens only at display, same as Python.

## Parity

Ported and live-tested against the real APIs:

- **Skins:** TUI (default on a tty; `--no-tui` forces the card), `--json`
  (exact top-level/pin/alert/spread/observation key contract, including
  populated `raw_payload`), `--card` (ANSI color on a tty, preset gauge
  order, pin-zone clock, `NO_COLOR`/`TERM=dumb`/mono respected),
  `--one-line` (+ `--format plain|waybar|tmux|polybar`), `--metrics`,
  `--metar`, `--compare`, `--mosaic`, `--watch`/`--jsonl` (+ notify).
- **Sources (all 11):** `metar` (AWC, 18 h history: today min/max,
  pressure tendency, precip onset), `nws` (points → nearest station →
  latest + 24-obs history, polygon-tested alert containment),
  `nws-alerts`, `open-meteo`, `open-meteo-aq` (AQI/UV fill), `radar`
  (RainViewer: metadata + 12 historical tiles fetched as one
  `execute_all` reactor batch with an 8 s bound, stale-tile fallback;
  grid decoded locally), `tides` (NOAA CO-OPS waterlevels within 50 km,
  level/temp/predictions concurrent), `buoy` (NDBC latest_obs,
  header-mapped columns), `sigmet` (AWC SIGMET + zero-hour G-AIRMET
  polygon containment), `airnow` and `lightning` (key-gated, skipped
  silently without credentials, exactly like Python).
- **Geo:** ICAO/IATA airport lookup, `lat,lon`, ZIP/place via Nominatim,
  empty query → IP guess labeled `(IP guess)`. A named query that does
  not resolve is an error — never an IP fallback.
- **Engine:** primary-source rules (usable = has temperature, not in
  error, ≤40 km unless explicit station ≤80 km; AQ-only rows never
  primary), per-field spreads (2 °C / ~5 kt / 10 % RH) over non-stale
  rows, 40/80 km warnings (incl. buoy/AirNow), adaptive watch refresh.
- **Concurrency:** every enabled source runs concurrently. The fan-out
  is three per-wave helper functions (≤5 `all {}` branches each —
  wider tuples with complex result types hit a BIR lowering limit in
  0.0.19) themselves run under one outer `all {}`, so all eleven
  sources overlap like Python's global fan-out. Deterministic merge
  afterwards in registry order, including the
  NWS→Open-Meteo pin-enrichment merge. `--compare` fetches both pins
  concurrently; `--mosaic` fetches up to six pins in two waves
  (deduped).
- **Cache:** one warm cache shared with the Python build (identical
  filenames and entry format, so either implementation warms the
  other). TTLs match Python per endpoint; stale entries serve on
  error/offline with the `stale cache` quality flag; URLs containing
  API keys/secrets are never persisted. `--offline` is real cache-only.
- **TUI:** console (card), source matrix with measured-history
  sparkline + hazards, search with recents/favorites and a place
  picker, pins organizer (reorder/delete/reorder-with-shift), watch
  mosaic, full-text alerts, help, explain glosses per field, nearby
  official-station lock (`x`), animated radar loop (12 historical
  frames, play/pause/step/speed, clock-driven). Keys mirror Python:
  `/ s u r p o w enter m a e c ? tab 1–9`, Shift+P preset (saved),
  Shift+R radar, `c` copies the summary via OSC 52. Favorite pins are
  prefetched in the background (light snapshots: no radar/tides/
  SIGMET/lightning) at boot and after each fetch, so switching pins is
  instant from cache with a refresh behind it; stale in-flight
  responses for a superseded query are dropped. Colors follow the
  active Omarchy theme (`colors.toml` roles, with Rust's
  day/mono/high-contrast/colorblind derivations).
- **Omarchy bar widget:** `omarchy-plugin/wxnow-obs/` (shared with the
  Rust build) — a station-honest pill + source-matrix popup driven by
  `wxnow --json`. Install: `cp -r omarchy-plugin/wxnow-obs
  ~/.config/omarchy/plugins/`, symlink this binary as
  `~/.local/bin/wxnow`, add `{"id": "wxnow.obs"}` to the center
  section of `~/.config/omarchy/shell.json` (hot-reloads).

## Known gaps vs the Python build

- **NWS stations** are collected paginated (`limit=25` +
  `pagination.next`): the full 82 KB single response trips the Blood
  HTTP client's chunked-response limit ("malformed: bad reply"),
  while Python fetches it in one piece. The nearest station is picked
  over all pages by haversine, matching Python's pick.
- **Times:** JSON uses UTC `Z` timestamps; the card/TUI clock uses the
  pin's UTC offset from an Open-Meteo `timezone=auto` probe (cached
  1 h), falling back to the system offset. `blood lint --fix` has been
  applied to the package sources; ~160 style warnings remain
  (silent-catch/clone-in-loop advice, mostly in dep files).
- Fetches within a source chain sequentially (e.g. NWS points →
  stations → latest → history), like Python's per-source tasks; guard
  timeouts are 5 s connect / 12 s total per request.

## Gates

```bash
blood check && BLOOD_NO_VERDICT_CACHE=1 blood test   # 38 tests, no network
```

Python's suite (`../tests/`, 412 tests) is unaffected and stays green.

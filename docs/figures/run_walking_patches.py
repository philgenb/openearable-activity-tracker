"""Where and why the run classifier reported walking during a run.

Writes two things:

1. A full-resolution figure of the whole recording in the style of
   step_replay_run.png, with the recognized walking highlighted. One PNG can
   not hold it, so it is split into parts with identical scales; index.html
   joins them into one continuous strip. Shows the recording itself, so keep
   it out of the repo (raw data).
2. A summary figure (flight minimum per step over time), safe to check in.

Usage, from open_wearable/:

    dart run tool/replay_activity_trace.dart --samples-csv <tmp> <session>.csv
    python ../docs/figures/run_walking_patches.py <session>.json \
        <tmp>/<session>_samples.csv <garmin>.fit <figure dir> [<summary>.png] \
        [--before]

Short data gaps are filled by the replay tool as in the app. The figure marks
them in orange; they are interpolated, not measured.

With --before the classifier of before 23.11.2026 is used (threshold 3.0, one
share for both directions, reset on every gap, one minimum for all steps
confirmed together, start of running not corrected). outside10k_flight_minimum.png
was made this way (from a replay with --no-gap-fill).

Requires pandas, numpy, matplotlib, fitparse.
"""

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

import fitparse
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

BEFORE = "--before" in sys.argv
if BEFORE:
    sys.argv.remove("--before")

# Same values as RunTracker in run_tracker.dart.
FLIGHT, LEAVE = (3.0, 0.6) if BEFORE else (3.5, 0.4)
WINDOW, MIN_STEPS, SHARE = 6.0, 4, 0.6
MAX_PAUSE, MAX_GAP, MERGE = 1.5, 0.12, 0.15
REASONS = {1: "no step for 1.5 s", 2: "data gap", 3: "under 4 steps", 4: "flight share"}

# Full-resolution figure. Pixel sizes are exact so that the parts join.
DPI, PX_PER_S, PART_S = 140, 100, 240
LEFT, RIGHT, TOP, BOTTOM, SPACE = 140, 150, 130, 80, 28
PANELS = (310, 310, 205, 232)
HEIGHT = TOP + sum(PANELS) + SPACE * 3 + BOTTOM
WALK, RUN, FILL = "#bcd7f5", "#fae4de", "#e67e00"
INK, GREEN, RED, GRAY = "#222222", "#2e8b57", "#c0392b", "#777777"


def classify(t, mag, steps, filled, flight=FLIGHT, leave=LEAVE, clear_on_gap=BEFORE):
    """Python copy of RunTracker. Returns running, reason and flight share.

    Running is corrected backwards whenever it begins, as in the recording.
    """
    running = np.zeros(len(t), bool)
    reason = np.zeros(len(t), np.uint8)
    share = np.full(len(t), np.nan)
    recent, last, last_gap, state = [], None, -1e9, False
    dips, new_dips, below = [], [], None  # (time, index), see RunTracker
    for i in range(len(t)):
        dt = 0 if last is None else t[i] - last
        if last is not None and -0.5 <= dt <= 0:
            continue
        last = t[i]
        if dt <= 0 or dt > MAX_GAP:
            last_gap, new_dips, below = t[i], [], None
            if clear_on_gap or dt <= 0 or dt > MAX_PAUSE:
                recent, dips, state = [], [], False
            running[i] = state
            reason[i] = 0 if state else 2
            continue
        if not filled[i] and mag[i] < flight:
            if below is None or t[i] - below > MERGE:
                dips.append((t[i], i))
                new_dips.append(t[i])
            below = t[i]
        recent = [r for r in recent if r[0] >= t[i] - WINDOW]
        dips = [d for d in dips if d[0] >= t[i] - WINDOW]
        if steps[i]:
            n = int(steps[i])
            if BEFORE:
                flights = n if new_dips else 0
            else:
                flights = min(n, sum(d >= t[i] - n * MAX_PAUSE for d in new_dips))
            recent += [(t[i], k >= n - flights) for k in range(n)]
            new_dips = []
        was, needed = state, leave if state else SHARE
        state = False
        if len(recent) < MIN_STEPS:
            reason[i] = 2 if t[i] - last_gap < WINDOW else 3
            continue
        share[i] = np.mean([r[1] for r in recent])
        if t[i] - recent[-1][0] > MAX_PAUSE:
            # The step detector also restarts after a gap.
            reason[i] = 2 if t[i] - last_gap < WINDOW else 1
        elif sum(r[1] for r in recent) >= len(recent) * needed:
            state = running[i] = True
            if not was and not BEFORE:
                walked = max((r[0] for r in recent if not r[1]), default=-np.inf)
                since, first = t[i], i
                for when, index in reversed(dips):
                    if when <= walked or since - when > MAX_PAUSE:
                        break
                    since, first = when, index
                running[first:i], reason[first:i] = True, 0
        else:
            reason[i] = 4
    return running, reason, share


def step_minima(t, mag, steps):
    """(time, minimum) for every accepted step."""
    out, prev = [], None
    for i in np.flatnonzero(steps):
        if prev is not None and t[i] - t[prev] < 1.5:
            k = prev + 1 + int(np.argmin(mag[prev + 1 : i + 1]))
            out.append((t[k], mag[k]))
        prev = i
    return out


def utc(ts):
    return ts.replace(tzinfo=timezone.utc).timestamp()


def clock(s):
    s = int(round(s))
    return f"{'-' if s < 0 else ''}{abs(s) // 60}:{abs(s) % 60:02d}"


session_json, samples_csv, fit_path, figure_dir = sys.argv[1:5]
summary_out = sys.argv[5] if len(sys.argv) > 5 else None

fit = fitparse.FitFile(fit_path)
garmin = pd.DataFrame(m.get_values() for m in fit.get_messages("record"))
timer = [
    (utc(m.get_value("timestamp")), m.get_value("event_type"))
    for m in fit.get_messages("event")
    if m.get_value("event") == "timer"
]
t0 = timer[0][0]
paused = [
    (a - t0, b - t0)
    for (a, kind), (b, following) in zip(timer, timer[1:])
    if kind == "stop_all" and following == "start"
]
t_end = timer[-1][0] - t0
garmin["x"] = garmin.timestamp.map(utc) - t0
garmin["spm"] = (garmin.cadence + garmin.fractional_cadence) * 2

session = json.loads(Path(session_json).read_text(encoding="utf8"))["session"]
runs = [
    tuple(datetime.fromisoformat(r[k]).astimezone().timestamp() - t0
          for k in ("startedAt", "endedAt"))
    for r in session["runs"]
]

data = pd.read_csv(samples_csv)
x_all, mag_all = data.sensor_seconds.values - t0, data.magnitude.values
filled_all = data.filled.values == 1
running, reason, share = classify(x_all, mag_all, data.steps.values, filled_all)
if not BEFORE:
    assert (running == (data.running.values == 1)).all(), "Python copy differs from app"

# Cause of every walking second inside the Garmin recording, pauses excluded.
dt_all = np.diff(x_all, prepend=x_all[0]).clip(0, MAX_GAP)
inside = (x_all >= 0) & (x_all < t_end)
for a, b in paused:
    inside &= ~((x_all >= a) & (x_all < b))
print(f"total {dt_all[inside].sum():.0f} s, walking {dt_all[inside & ~running].sum():.0f} s")
for k, name in REASONS.items():
    print(f"  {name}: {dt_all[inside & (reason == k)].sum():.0f} s")
for threshold in (3.0, 3.5, 4.0):
    for leave in (0.6, 0.4):
        for clear in (True, False):
            r, _, _ = classify(
                x_all, mag_all, data.steps.values, filled_all, threshold, leave, clear
            )
            print(f"  threshold {threshold}, leave at {leave}, reset on gap {clear}: "
                  f"walking {dt_all[inside & ~r].sum():.0f} s")

lo, hi = min(a for a, _ in runs) - 5, max(b for _, b in runs) + 3
keep = np.flatnonzero((x_all >= lo) & (x_all <= hi))
x, mag, steps, dt = x_all[keep], mag_all[keep], data.steps.values[keep], dt_all[keep]
running, reason, share = running[keep], reason[keep], share[keep]
vertical, gyro = data.vertical.values[keep], data.gyro.values[keep]
filled = filled_all[keep]
# Filled gaps from the last sample before to the first one after.
edges = np.flatnonzero(np.diff(np.r_[0, filled.astype(int), 0]))
gaps = [(max(a - 1, 0), min(b, len(x) - 1)) for a, b in zip(edges[::2], edges[1::2])]
print(f"{len(gaps)} filled gaps, {sum(x[b] - x[a] for a, b in gaps):.1f} s, "
      f"longest {max((x[b] - x[a] for a, b in gaps), default=0):.2f} s")

patches = []
edges = np.flatnonzero(np.diff(np.r_[0, (~running).astype(int), 0]))
for a, b in zip(edges[::2], edges[1::2]):
    seconds = {k: dt[a:b][reason[a:b] == k].sum() for k in REASONS}
    low = share[a:b][reason[a:b] == 4]
    patches.append((
        x[a],
        x[b] if b < len(x) else x[-1],
        max(seconds, key=seconds.get),
        round(100 * float(low.min())) if len(low) else None,
    ))


def broken(values):
    """Times and values with NaN at data gaps, so no line crosses them."""
    gaps = np.flatnonzero(np.diff(x) > MAX_GAP) + 1
    return np.insert(x, gaps, x[gaps] - 1e-3), np.insert(values, gaps, np.nan)


signals = [broken(v) for v in (mag, vertical, gyro)]
v_max, g_max = np.ceil(np.abs(vertical).max()), np.ceil(gyro.max())

# Single steps only: '+n' steps have no interval of their own.
at = np.flatnonzero(steps)
rate = np.array([
    (x[j], 1 / (x[j] - x[i]))
    for i, j in zip(at, at[1:])
    if steps[j] == 1 and x[j] - x[i] < 1.5
])
shown = garmin[(garmin.x >= 0) & (garmin.x <= t_end) & (garmin.spm > 0)]
# Break the reference line during Garmin pauses.
garmin_x = np.r_[shown.x, [(a + b) / 2 for a, b in paused]]
garmin_y = np.r_[shown.spm / 60, [np.nan] * len(paused)]
garmin_x, garmin_y = garmin_x[np.argsort(garmin_x)], garmin_y[np.argsort(garmin_x)]

# Patch labels, staggered over two rows where they would overlap.
labels, row_end = [], [-1e9, -1e9]
for a, b, cause, low in patches:
    detail = f"{low} % flight steps" if cause == 4 else REASONS[cause]
    text = f"walking {b - a:.1f} s ({detail})"
    half = len(text) * 10.5 / PX_PER_S / 2
    # Long patches repeat the label, so that it is always on the screen.
    repeats = max(1, int((b - a) // 8))
    for n in range(repeats):
        mid = a + (b - a) * (n + 0.5) / repeats
        row = next((r for r in (0, 1) if mid - half > row_end[r]), None)
        if row is None:
            continue  # No room; the shading still marks the patch.
        row_end[row] = mid + half + 0.2
        labels.append((mid, half, row, text))
print(f"{len(patches)} patches, {len(labels)} labels")

out_dir = Path(figure_dir)
out_dir.mkdir(parents=True, exist_ok=True)
plt.rcParams.update({"font.size": 10})
start, stop = np.floor(x[0] / 10) * 10, np.ceil(x[-1] / 10) * 10
parts = []
for number, p0 in enumerate(np.arange(start, stop, PART_S), 1):
    p1 = min(p0 + PART_S, stop)
    inner = int(round((p1 - p0) * PX_PER_S))
    width = LEFT + inner + RIGHT
    fig = plt.figure(figsize=(width / DPI, HEIGHT / DPI), dpi=DPI, facecolor="white")
    axes, y = [], HEIGHT - TOP
    for h in PANELS:
        y -= h
        axes.append(fig.add_axes((LEFT / width, y / HEIGHT, inner / width, h / HEIGHT)))
        y -= SPACE
    ticks = np.arange(p0, p1 + 0.5, 1)
    for ax in axes:
        ax.axvspan(max(p0, x[0]), min(p1, x[-1]), color=RUN, lw=0)
        for a, b, *_ in patches:
            if b > p0 and a < p1:
                ax.axvspan(max(a, p0), min(b, p1), color=WALK, lw=0)
        ax.set_xlim(p0, p1)
        ax.set_xticks(ticks, [])
        ax.margins(x=0)
    for ax, (sx, sy) in zip(axes, signals):
        w = (sx >= p0 - 1) & (sx <= p1 + 1)
        ax.plot(sx[w], sy[w], color=INK, lw=0.8)
    gap_end = [-1e9] * 4
    for a, b in gaps:
        if x[b] > p0 and x[a] < p1:
            for ax, values in zip(axes, (mag, vertical, gyro)):
                ax.plot(x[a : b + 1], values[a : b + 1], color=FILL, lw=2.4)
            # A row below for neighbours; more than that is left out.
            mid = (x[a] + x[b]) / 2
            row = next((r for r in range(4) if mid - 0.5 > gap_end[r]), None)
            if row is not None:
                gap_end[row] = mid + 0.5
                axes[2].text(mid, g_max * (0.96 - 0.13 * row),
                             f"filled {x[b] - x[a]:.2f} s", color="#a85b00",
                             fontsize=8, ha="center", va="top")

    top, vert, gyro_ax, rate_ax = axes
    side = {"xycoords": ("axes fraction", "data"), "textcoords": "offset points",
            "va": "center", "fontsize": 9}
    for level, text, color, style in (
        (19.4, "clip ±2 g\n(per axis)", "#999999", "-."),
        (9.80665, "1 g", GRAY, ":"),
        (FLIGHT, f"{FLIGHT:g} m/s²", RED, "--"),
    ):
        top.axhline(level, color=color, lw=1, ls=style)
        top.annotate(text, (1, level), (6, 0), color=color, **side)
    top.set_ylim(-0.6, 25.5)
    top.set_ylabel("|acceleration|\n(m/s²)")
    for mid, half, row, text in labels:
        if mid + half > p0 and mid - half < p1:
            top.text(mid, 1.02 + row * 0.085, text, transform=top.get_xaxis_transform(),
                     ha="center", va="bottom", color="#333333", fontsize=9)
    for run in runs:
        for moment, text in zip(run, ("app run start", "app run stop")):
            if p0 <= moment <= p1:
                top.axvline(moment, color="black", lw=1.4)
                top.text(moment + 0.06, 25, text, va="top", fontsize=9)

    for i in at:
        if p0 <= x[i] <= p1:
            vert.axvline(x[i], color=GREEN, lw=0.7)
            if steps[i] > 1:
                vert.text(x[i], v_max * 0.95, f"+{steps[i]}", color=GREEN, va="top",
                          ha="center", fontsize=9, fontweight="bold")
    vert.set_ylim(-v_max, v_max)
    vert.set_ylabel("vertical accel.,\nlow-passed (m/s²)")
    vert.text(p0 + 0.1, -v_max * 0.96, "green lines: counted steps · '+n': several at once",
              color=GREEN, fontsize=9, va="bottom",
              bbox={"facecolor": "white", "alpha": 0.8, "lw": 0, "pad": 1.5})

    gyro_ax.set_ylim(-0.2, g_max)
    gyro_ax.set_ylabel("|gyro|\n(rad/s)")

    w = (rate[:, 0] >= p0) & (rate[:, 0] <= p1)
    rate_ax.plot(garmin_x, garmin_y, color=GRAY, lw=1, ls="--")
    rate_ax.plot(rate[w, 0], rate[w, 1], "o", color=INK, ms=3.5)
    rate_ax.set_ylim(0, 3.8)
    rate_ax.set_ylabel("step rate\n(steps/s)")
    rate_ax.set_xticks(ticks, [clock(s) for s in ticks])
    rate_ax.set_xlabel("time since Garmin start (min:s)")
    rate_ax.annotate("dashed:\nGarmin", (1, 2.75), (6, 0), color=GRAY, **side)
    for a, b in paused:
        if b > p0 and a < p1:
            rate_ax.text((a + b) / 2, 0.4, "Garmin paused", ha="center", fontsize=9)

    fig.text(LEFT / width, 1 - 10 / HEIGHT,
             f"Outdoor run 10.6 km, part {number} ({clock(p0)} to {clock(p1)}) · "
             "blue: recognized as walking, red: recognized as running, orange: filled data gap · 1 person, 100 Hz",
             va="top")
    name = f"part_{number:02d}.png"
    fig.savefig(out_dir / name, dpi=DPI)
    plt.close(fig)
    parts.append((name, inner))

# One continuous strip: only the plot areas of the parts, axes stay in view.
crops = "".join(
    f'<div style="width:{w}px;background-image:url({n});'
    f'background-position:-{LEFT}px 0"></div>'
    for n, w in parts
)
first, first_w = parts[0]
(out_dir / "index.html").write_text(
    f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>Run figure</title><style>
body {{ margin: 0; background: white; }}
#scroll {{ overflow-x: scroll; position: relative; }}
#strip {{ display: flex; width: max-content; height: {HEIGHT}px; }}
#strip > div {{ flex: none; height: {HEIGHT}px; background-repeat: no-repeat; }}
#strip > .side {{ position: sticky; z-index: 1; background-color: white; background-image: url({first}); }}
/* Hides the halves of the time labels of part 1 next to the axes. */
#strip > .side::after {{ content: ""; position: absolute; left: 0; right: 0; bottom: 0; height: {BOTTOM - 11}px; background: white; }}
/* Replaces the titles of the parts, which repeat and would be cut off. */
#title {{ position: absolute; inset: 0 0 auto 0; height: 38px; z-index: 2; background: white; font: 19px "DejaVu Sans", sans-serif; padding: 8px {LEFT}px 0; box-sizing: border-box; }}
#wrap {{ position: relative; }}
</style></head><body><div id="wrap">
<div id="title">Outdoor run 10.6 km · blue: recognized as walking, red: recognized as running, orange: filled data gap · 1 person, 100 Hz · scroll sideways</div>
<div id="scroll"><div id="strip"><div class="side" style="left:0;width:{LEFT}px"></div>{crops}<div class="side" style="right:0;width:{RIGHT}px;background-position:-{LEFT + first_w}px 0"></div></div></div>
</div><script>
// index.html#2720 opens at that second of the run.
const s = parseFloat(location.hash.slice(1));
if (!isNaN(s)) document.getElementById('scroll').scrollLeft = (s - ({start})) * {PX_PER_S};
</script></body></html>
""",
    encoding="utf8",
)
print(f"{len(parts)} parts, {sum(w for _, w in parts)} px wide in total")

if summary_out:
    m = pd.DataFrame(step_minima(x, mag, steps), columns=["x", "v"])
    m = m[(m.x >= 0) & (m.x < t_end)]
    q = m.groupby((m.x // 60).astype(int)).v.quantile([0.1, 0.5, 0.9]).unstack()
    w = pd.DataFrame({"x": x, "walk": dt * ~running, "all": dt})
    w = w[(w.x >= 0) & (w.x < t_end)]
    w = w.groupby((w.x // 60).astype(int))[["walk", "all"]].sum()
    q, w = q.iloc[:-1], w.iloc[:-1]  # the last minute is partial
    ink, muted, grid = "#0b0b0b", "#52514e", "#e4e3df"
    blue, orange = "#2a78d6", "#eb6834"
    plt.rcParams.update({"font.size": 10, "axes.edgecolor": muted})
    fig, (ax, bx) = plt.subplots(
        2, 1, figsize=(8, 5.6), dpi=200, sharex=True, height_ratios=[3, 2]
    )
    fig.patch.set_facecolor("#fcfcfb")
    ax.fill_between(q.index, q[0.1], q[0.9], color=blue, alpha=0.18, lw=0,
                    label="10.–90. Perzentil")
    ax.plot(q.index, q[0.5], color=blue, lw=2, label="Median")
    ax.axhline(FLIGHT, color=ink, lw=1, ls="--", label=f"Schwelle {FLIGHT:g} m/s²".replace(".", ","))
    ax.set_ylabel("Minimum von |a|\nje Schritt (m/s²)", color=ink)
    ax.set_ylim(0, 6)
    ax.set_title("10,6-km-Lauf: Das Flug-Minimum wandert zur Schwelle",
                 loc="left", color=ink, fontsize=11, fontweight="bold")
    ax.legend(frameon=False, ncol=3, loc="upper left", labelcolor=ink)
    bx.bar(w.index, 100 * w.walk / w["all"], color=orange, width=0.8)
    bx.set_ylabel("als Gehen\nerkannt (% der Zeit)", color=ink)
    bx.set_xlabel("Minute des Laufs", color=ink)
    bx.set_ylim(0, 100)
    for a in (ax, bx):
        a.set_facecolor("#fcfcfb")
        a.grid(axis="y", color=grid, lw=0.8)
        a.set_axisbelow(True)
        a.spines[["top", "right"]].set_visible(False)
        a.tick_params(colors=muted)
    fig.tight_layout()
    fig.savefig(summary_out, facecolor=fig.get_facecolor())

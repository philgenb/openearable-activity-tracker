"""Step rate per minute of the outdoor 6 km run (19.11.2026): live app vs.
replay with the fixed engine vs. Garmin reference cadence.

Raw data stays local (not in the repo). Usage, from open_wearable/:

    dart run tool/replay_activity_trace.dart --steps-csv <tmp> <session>.csv
    python ../docs/figures/outside6k_step_rate.py <session>.csv \
        <tmp>/<session>_steps.csv <garmin>.fit

Requires pandas, numpy, matplotlib, fitparse.
"""

import sys
from datetime import timezone

import fitparse
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

session_csv, replay_csv, fit_path = sys.argv[1:4]
out = sys.argv[4] if len(sys.argv) > 4 else "outside6k_step_rate.png"

records = pd.DataFrame(
    m.get_values() for m in fitparse.FitFile(fit_path).get_messages("record")
)
times = records.timestamp.apply(lambda t: t.replace(tzinfo=timezone.utc).timestamp())
start, end = times.iloc[0], times.iloc[-1]
minutes = np.arange(int((end - start) // 60) + 1)


def per_minute(t, steps):
    inside = (t >= start) & (t < start + 60 * len(minutes))
    m = ((t[inside] - start) // 60).astype(int)
    return np.bincount(m, weights=steps[inside], minlength=len(minutes))


live = pd.read_csv(session_csv, usecols=["sensor_seconds", "step_delta"])
replay = pd.read_csv(replay_csv)
# Garmin cadence is strides per minute (one foot); x2 gives steps.
garmin = (
    pd.Series(records.cadence.values * 2, index=((times - start) // 60).astype(int))
    .groupby(level=0)
    .mean()
    .reindex(minutes)
)
# The last minute is partial; plot full minutes only.
full = minutes[:-1]
live_m = per_minute(live.sensor_seconds.values, live.step_delta.values)[:-1]
replay_m = per_minute(replay.sensor_seconds.values, replay.steps.values)[:-1]

ink, muted, grid = "#0b0b0b", "#52514e", "#e4e3df"
plt.rcParams.update({"font.size": 10, "axes.edgecolor": muted})
fig, ax = plt.subplots(figsize=(8, 4), dpi=200)
fig.patch.set_facecolor("#fcfcfb")
ax.set_facecolor("#fcfcfb")
ax.plot(full, garmin.values[:-1], color=muted, lw=2, ls="--",
        label="Garmin (Referenz)")
ax.plot(full, live_m, color="#eb6834", lw=2, label=f"App live ({live_m.sum():.0f})")
ax.plot(full, replay_m, color="#2a78d6", lw=2,
        label=f"Replay neu ({replay_m.sum():.0f})")
ax.set_xlabel("Minute des Laufs", color=ink)
ax.set_ylabel("Schritte pro Minute", color=ink)
ax.set_ylim(0, 200)
ax.grid(axis="y", color=grid, lw=0.8)
ax.spines[["top", "right"]].set_visible(False)
ax.tick_params(colors=muted)
ax.legend(frameon=False, loc="upper center", bbox_to_anchor=(0.5, -0.2),
          ncol=3, labelcolor=ink)
ax.set_title("6-km-Lauf draußen: Schritte pro Minute", loc="left", color=ink,
             fontsize=11, fontweight="bold")
fig.tight_layout()
fig.savefig(out, facecolor=fig.get_facecolor())
print(f"live {live_m.sum():.0f}, replay {replay_m.sum():.0f}, "
      f"garmin {garmin.values[:-1].sum():.0f} steps in {len(full)} full minutes")

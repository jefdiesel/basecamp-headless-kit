#!/usr/bin/env python3
"""Cut the dead time of `run` steps (an app restart) out of a demo recording.

  demo_cut.py <name.events> <raw.mp4> <out.mp4>

Each `cut <start> <end>` event in the timeline marks a span to drop; KEEP seconds of its start stay,
so the viewer sees the app go away before it comes back. Every later event is moved back by what
was dropped (events inside a cut move to its start), and the timeline is rewritten in place (the
original is kept as <name>.events.uncut). With no cut it just copies the video.
"""
import os, shutil, subprocess, sys

KEEP = 0.4
events, src, out = sys.argv[1:4]
rows = [l.rstrip("\n").split(" ", 2) for l in open(events) if l.strip()]
cuts = sorted((float(r[1]) + KEEP, float(r[2])) for r in rows if r[0] == "cut")
cuts = [(a, b) for a, b in cuts if b > a]
if not cuts:
    shutil.copy(src, out); sys.exit(0)

def shift(t):
    gone = 0.0
    for a, b in cuts:
        if t >= b: gone += b - a
        elif t > a: return a - gone          # inside a cut: to its start
    return t - gone

shutil.copy(events, events + ".uncut")
with open(events, "w") as f:
    for r in rows:
        if r[0] == "cut": continue
        r[1] = f"{shift(float(r[1])):.2f}"
        f.write(" ".join(r) + "\n")
keep = "+".join(f"between(t,{a:.3f},{b:.3f})" for a, b in cuts)
subprocess.run([os.environ.get("DEMO_FFMPEG", "ffmpeg"), "-v", "error", "-y", "-i", src, "-vf", f"select='not({keep})',setpts=N/10/TB",
                "-r", "10", "-c:v", "libx264", "-crf", "22", "-preset", "veryfast", "-pix_fmt", "yuv420p", out],
               check=True)
print(f"cut {sum(b - a for a, b in cuts):.1f} s in {len(cuts)} span(s)")

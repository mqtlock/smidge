"""Writes the timer sound: python3 scripts/make-chime.py scripts/Chime.wav
The system's Glass sound three times, louder than macOS can play it by itself."""
import struct, subprocess, sys, tempfile, wave
GAIN, EVERY, TIMES = 2.5, 1.8, 3  # 2.5 is +8 dB; Glass peaks at 0.2, so nothing clips
with tempfile.NamedTemporaryFile(suffix=".wav") as f:
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16", "/System/Library/Sounds/Glass.aiff", f.name], check=True)
    with wave.open(f.name) as w:
        params, frames = w.getparams(), w.readframes(w.getnframes())
glass = [int(x * GAIN) for x in struct.unpack(f"<{len(frames) // 2}h", frames)]
assert max(map(abs, glass)) < 32767, "would clip"
gap = int(EVERY * params.framerate) * params.nchannels
with wave.open(sys.argv[1], "wb") as w:
    w.setparams(params)
    one = (glass + [0] * gap)[:max(gap, len(glass))]
    w.writeframes(struct.pack(f"<{len(one) * TIMES}h", *one * TIMES))

"""Render the three spoken gift cues and their captions with Kokoro ONNX 0.4.9.

Install kokoro-onnx==0.4.9 in the authoring environment. Supply kokoro-v1.0.onnx
and voices-v1.0.bin from the kokoro-onnx model-files-v1.0 release together in
model_dir. The Suite ships the recording and cue sheet. It runs no voice model.
"""
import argparse
import json
from pathlib import Path
import wave

import numpy as np
import onnxruntime as rt
from kokoro_onnx import Kokoro

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("model_dir", type=Path)
parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parents[1] / "src" / "christmas-media")
args = parser.parse_args()
root, out = args.model_dir, args.output
out.mkdir(parents=True, exist_ok=True)
opts = rt.SessionOptions()
opts.intra_op_num_threads = 4
opts.inter_op_num_threads = 1
model = rt.InferenceSession(str(root / "kokoro-v1.0.onnx"), opts, providers=["CPUExecutionProvider"])
voice = Kokoro.from_session(model, str(root / "voices-v1.0.bin"))
sentences = ["Pick your present!", "One might have a free optimization in it.", "Good luck!"]
style = voice.get_voice_style("bm_george") * .78 + voice.get_voice_style("bm_lewis") * .22
cues, clips, cursor = [], [], 0
for i, sentence in enumerate(sentences):
    samples, rate = voice.create(sentence, voice=style, speed=[.93,.95,.91][i], lang="en-gb")
    active = np.flatnonzero(np.abs(samples) > .002)
    if not len(active): raise RuntimeError("Empty speech")
    samples = samples[max(0, active[0]-int(.025*rate)):active[-1]+int(.055*rate)+1].copy()
    taper = min(int(.005*rate), len(samples)//2)
    samples[:taper] *= np.linspace(0, 1, taper)
    samples[-taper:] *= np.linspace(1, 0, taper)
    cues.append(dict(start=round(cursor/rate,3), end=round((cursor+len(samples))/rate,3),text=sentence))
    gap = round((.22 if i < 2 else .1)*rate)
    clips.extend([samples, np.zeros(gap,dtype=np.float32)])
    cursor += len(samples)+gap
audio = np.concatenate(clips)
samples = np.round(audio * (.88 * 32767 / max(np.abs(audio)))).astype("<i2")
with wave.open(str(out / "christmas-santa-invitation.wav"), "wb") as wav:
    wav.setparams((1,2,rate,0,"NONE","not compressed"))
    wav.writeframes(samples.tobytes())
data = dict(duration=round(len(samples)/rate,3), cues=cues)
(out / "christmas-santa-invitation.json").write_text(json.dumps(data, indent=2)+"\n","utf8")
print(data)


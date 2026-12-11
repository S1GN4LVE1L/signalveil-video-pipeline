"""Word list [{word, start, end, p}] of an audio file by faster-whisper, as JSON on stdout. Run by its own venv's python
(bin/check.py, SV_FASTER_WHISPER). Usage: fw_words.py <audio> <model> <terms prompt>"""
import json, sys
from faster_whisper import WhisperModel

audio, model, prompt = sys.argv[1:4]
segments, _ = WhisperModel(model, device="cpu", compute_type="int8").transcribe(
    audio, language="en", word_timestamps=True, initial_prompt=prompt or None, hotwords=prompt or None)
print(json.dumps([{"word": w.word.strip(), "start": w.start, "end": w.end, "p": w.probability}
                  for s in segments for w in s.words]))

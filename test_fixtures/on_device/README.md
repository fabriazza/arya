# On-device fixtures (Phase 4)

Real (not fake) fixture files, shared by both iOS (`ios/NeoMindTests/`) and
Android (`android/app/src/test/`) on-device wrapper unit tests - see
PLAN.md's Phase 4 "Verification strategy". These exercise the actual
STT/OCR/document-extraction code paths without needing a microphone/camera
(unavailable in Simulator/emulator).

## Files

- `speech_sample.wav` - 16-bit PCM mono WAV, macOS `say` TTS reading "Buy
  milk, eggs, and bread". Used by WhisperWrapper/whisper.cpp STT tests.
- `document_sample.pdf` - single-page PDF containing the text "Team
  meeting notes: ship the beta Friday." Used by PdfWrapper/pdfbox-android
  document-text-extraction tests.
- `image_sample.png` - a high-resolution (1854x2400) rasterization of the
  same PDF page (via `qlmanage -t -s 2400`, not `sips`, which only rendered
  at 612x792/72dpi - too low-res for ML Kit/Vision to reliably OCR, found
  while testing this). Genuine image containing rendered text pixels, not
  vector text. Used by OcrWrapper/ML Kit OCR tests.

## Regenerating

```bash
say -o /tmp/speech.aiff "Buy milk, eggs, and bread"
afconvert -f WAVE -d LEI16 /tmp/speech.aiff test_fixtures/on_device/speech_sample.wav

printf 'Team meeting notes: ship the beta Friday.\n' > /tmp/doc_note.txt
cupsfilter /tmp/doc_note.txt > test_fixtures/on_device/document_sample.pdf
qlmanage -t -s 2400 -o /tmp/regen test_fixtures/on_device/document_sample.pdf
cp /tmp/regen/document_sample.pdf.png test_fixtures/on_device/image_sample.png
```

# Mana Fountain for Mac

A native Mac audio player wearing the [Mana Fountain](https://github.com/elisalien/mana-fountain-winamp) Winamp skin. `dist/Mana Fountain.html` is the same player as a single file for any browser, limited to the formats that browser supports.

![Animated preview of the player and equalizer](dist/preview.gif)

*Preview of the skin, player and equalizer. The playlist opens below.*

## Formats

WebKit plays MP3, AAC, M4A, ALAC, FLAC, WAV and AIFF. Bundled decoders handle the rest: OGG, Opus, WMA, APE, WavPack, TTA, Musepack, DSD, DTS, AC3, the sound of video files, tracker modules (MOD, XM, IT, S3M) and console music (NSF, SPC, GBS, VGM; first track, 3 minutes at most). MIDI and DRM-protected files are not supported.

## First launch

The app has no paid Apple signature, so macOS blocks it once. Open it, then go to System Settings > Privacy & Security and choose **Open Anyway**.

## Build

GitHub Actions builds the universal app and plays sample files in it (`.github/workflows/build.yml`). `python build.py` repacks the player page after a skin change; it needs `Pillow`, `fonttools` and the skin repository next to this one.

## License

[MIT](LICENSE). FFmpeg (LGPL), libopenmpt (BSD) and game-music-emu (LGPL) run as separate programs, built from unmodified sources by `app/decoders.sh`.

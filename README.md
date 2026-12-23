<p align="center">
  <a href="https://macloving.app/apps/tunetag"><img src="Docs/icon.png" width="128" height="128" alt="TuneTag app icon"></a>
</p>

<h1 align="center">TuneTag for Mac</h1>

<p align="center"><strong>Fix the tags, artwork and file names of your music.</strong></p>

<p align="center">
  <img alt="macOS: 26+" src="https://img.shields.io/badge/macOS-26%2B-1f6feb">
  <img alt="Mac: Apple silicon" src="https://img.shields.io/badge/Mac-Apple%20silicon-444">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/License-GPL--3.0-2ea043">
  <img alt="Price: Free" src="https://img.shields.io/badge/Price-Free-8957e5">
</p>

<p align="center">
  <a href="https://macloving.app/download/tunetag"><strong>Download</strong></a> ·
  <a href="https://macloving.app/apps/tunetag">Website</a> ·
  <a href="#features">Features</a> ·
  <a href="#questions">Questions</a> ·
  <a href="https://macloving.app/support">Support</a>
</p>

Edit titles, artists, artwork, lyrics and file names in MP3, M4A, FLAC and many more formats. Preview batch changes and put old tags back.

<!-- screenshot: Docs/screenshot-light.png and Docs/screenshot-dark.png go here once they exist -->

## What it does

Drop songs or whole folders on the window and they show up as a list you can type in. Select one file or a few hundred, and the panel on the right shows what they share. Change a field there and it changes in all of them.

Nothing is written to your files until you save. Changed values show in your accent color, and you can undo them one step at a time. After a save, History still has the old tags, artwork and names, and can put them back. It keeps them for 30 days unless you choose otherwise.

Rename files from their tags with a pattern such as %artist%/%album%/%title%, where each slash makes a folder. It works the other way too: TuneTag can read the artist, title and track number out of a file name.

For bigger jobs, put steps together: find and replace, change case, number tracks, move featured artists, repair garbled text, resize artwork and more. You see the result for every file before you apply it, and you can save the steps to use again.

Look up an album on MusicBrainz to fill in its tags and cover, and pick which track belongs to which file. Lyrics come from LRCLIB. The sidebar finds files with missing details, missing or small artwork, no track number, and duplicates.

TuneTag is free and open source.

Use it to:

- Clean up a folder of badly named downloads
- Give every song in an album the same artist, year and cover
- Sort loose files into artist and album folders
- Find songs with missing tags or artwork

## Features

- **Nearly every field:** Title, artist, album, composer, producer, BPM, key, rating, comments and more. Add any custom field you need.
- **Many files at once:** Select files and edit them together in the panel beside the list.
- **Rename and sort:** Build file names and folders from tags, or fill in tags from file names.
- **Batch steps:** Combine 16 kinds of steps, check the preview, and save them as an action.
- **Album lookup:** Fill in tags and covers from MusicBrainz and the Cover Art Archive.
- **Artwork:** Drop, paste, resize or save covers. A file can hold several pictures.
- **Lyrics:** Write lyrics yourself or look them up on LRCLIB.
- **History:** See what each save changed and put back the old tags, artwork and names.
- **Library checks:** Find missing details, missing or small artwork, missing track numbers and duplicates.
- **Export and import:** Save a list as CSV, JSON, HTML, a playlist or plain text. Edit the CSV in Numbers or Excel and read it back in.

## Install

1. [Download TuneTag](https://macloving.app/download/tunetag) from macloving.app.
2. Open the disk image and drag TuneTag to Applications.
3. Open it. TuneTag checks macloving.app for updates and installs them when you agree.

The download is signed and notarized by Apple. It's free, with no Macloving account.

## Requirements

- macOS 26 or later
- A Mac with Apple silicon
- Reads and writes MP3, AAC, M4A, M4B, FLAC, Ogg Vorbis, Opus, Speex, WAV, AIFF, DSF, DFF, APE, WavPack, TTA, TAK, OptimFROG, Musepack, WMA, Matroska audio and tracker modules.
- Tracker modules can hold only a title and a comment. Shorten files can be read and renamed, but not tagged.
- Album and lyrics lookup need an internet connection.

## Privacy

- **Network:** Checks macloving.app for updates. Album lookup sends the artist and album you search for to MusicBrainz and gets covers from the Cover Art Archive. Lyrics lookup sends the title and artist to LRCLIB. Lookups run only when you ask for them.
- **Your data:** Your music stays on your Mac and is never uploaded. The old tags and artwork that History needs are kept on your Mac.
- **AI:** TuneTag uses no AI.

Read the full [privacy policy](https://macloving.app/privacy).

## Questions

### Does editing tags change the sound?

No. TuneTag changes only the tags, artwork and file name. The audio itself is left as it was.

### What if I save a mistake?

Open History and put the files back. It restores the old tags, artwork and names, and keeps them for 30 days unless you change that in Settings.

### Can it recognize a song by its sound?

No. Album lookup searches by artist and album name.

### Is it free?

Yes. It is free and open source under the GPL-3.0 license, and needs no account.

## Build from source

You need Xcode 27 or later.

```bash
git clone https://github.com/maclovingapp-org/TuneTag.git
cd TuneTag
open TuneTag.xcodeproj
```

Pick the **TuneTag** scheme, choose your own team under Signing & Capabilities, and press Run.

[Docs/DEVELOPMENT.md](Docs/DEVELOPMENT.md) explains how the code is laid out and tested.

## Help and contributing

- Found a bug or have an idea? [Open an issue](https://github.com/maclovingapp-org/TuneTag/issues).
- Want to send a change? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Found a security problem? Please report it privately. [SECURITY.md](SECURITY.md) explains how.

## More free Mac apps from Macloving

- [Keyclack](https://github.com/maclovingapp-org/Keyclack): Hear the sound of a mechanical keyboard as you type, on the keyboard you already have.
- [Melo](https://github.com/maclovingapp-org/Melo): A fast, compact native macOS music player that plays virtually every audio format out of the box.
- [MIDI Maker AI](https://macloving.app/apps/midimaker): Turn a recording into MIDI you can edit.
- [MIDI Studio](https://github.com/maclovingapp-org/MIDIStudio): Write, edit and export MIDI songs.

See [all apps](https://macloving.app/apps).

## License

TuneTag is released under the [GPL-3.0 license](LICENSE). Third-party parts keep their own licenses.

The Macloving and TuneTag names, logos and icons are not covered by that license. Please use your own if you publish a changed version.

© 2026 Macloving, a Space Cherries LLC product.

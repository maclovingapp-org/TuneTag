# TuneTag design

## Goal

A tag editor as capable as Mp3tag that a first-time user can work with straight away. Edits are safe to try because
nothing is written until Save, and every batch change shows its result before it's applied.

## Decisions

| Decision | Reason |
| --- | --- |
| TagLib 2 for reading and writing | It covers nearly every format in one library, is maintained, and its LGPL 2.1 licence works with GPL-3.0. |
| TAK, OptimFROG and TTA files with APEv2 tags handled in our bridge | TagLib doesn't read them there. |
| Edits wait for Save | A mistake across hundreds of files costs an undo, not a repair. |
| Save works on a clone, reads it back, then swaps it in | A crash or full disk leaves the original file whole. |
| History is stored before the first write | A save that's cut short can still be put back. |
| One batch engine for renaming, tagging and cleaning | Steps can be combined, previewed the same way and saved as actions. |
| Mp3tag-style patterns (`%artist%`, `$num(...)`, `[...]`) | Mp3tag users know them, and a menu inserts them for everyone else. |
| AppKit table | Stays quick with 10,000 files and has native column handling. |
| MusicBrainz, Cover Art Archive and LRCLIB | Free to use without an account. |

## Licence

TuneTag is GPL-3.0. TagLib is offered under LGPL 2.1 or MPL 1.1; TuneTag uses it under LGPL 2.1, because MPL 1.1 code
can't be combined with GPL code. Any new dependency must have a licence that works with GPL-3.0.

## Left out

- **Discogs and AcoustID:** both need an account and a key from the owner.
- **iTunes Search:** its terms limit artwork to promoting Apple's store.
- **App Store version:** the app is a direct download, without the sandbox.

## Limits

- Tracker modules hold only a title and a comment.
- TagLib can't save tags in Shorten files. TuneTag reads and renames them, and says so when a tag can't be saved.
- TAK and OptimFROG were tested with files built for the tests, not with recordings made by those encoders.
- macOS can't play every format TuneTag can tag.

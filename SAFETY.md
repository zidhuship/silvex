# Is Silvex safe?

Some antivirus scanners show a warning for the Silvex disk image. We looked into it, and we believe it is a false alarm. This page explains what sets it off, what we checked, and what we could not confirm.

Checked on 25 December 2026, for Silvex 2.0. Version 2.0.1 has the same Engine, so expect similar warnings.

## What VirusTotal shows

| File | Result |
| --- | --- |
| `Silvex.dmg` (2.0) | 7 of 59 scanners show a warning |
| `Engine.tar.xz`, the packed Engine inside it | 12 of 59 scanners show a warning |
| The Silvex app itself | 0 of 64 |

The results can change as scanners update. [See the current result for the 2.0 disk image](https://www.virustotal.com/gui/file/86471e82969f0267d58098b07873169937e3dc80fb2d150d5ceb5888c47e1aab).

## Why it probably happens

- **It carries Windows files.** Silvex runs a Windows game on a Mac, so the Engine holds more than 750 Windows files, nearly all of them from Wine. That is unusual inside a Mac app.
- **The game loader works like a loader.** It puts the game's code into memory and starts programs. Some malware does this too, so scanners are wary of it.
- **Silvex is not signed with a paid Apple developer account.** Scanners have no known publisher to trust, and macOS shows its own warning.

Most of the warnings use broad names, such as "MalwareX-gen", not the name of a specific known virus. One scanner says "Reverseshell", so we looked for that directly.

## What we checked

- The disk image on GitHub is exactly the one we built.
- All 755 Windows files from Wine match our own Wine build, apart from build dates and a hidden user name.
- The Wine source we built from matches its expected checksum.
- We found nothing in the game loader's source that lets anyone connect to your Mac or that sends your data out. It blocks the game from reaching the internet.
- The four web domains VirusTotal listed for the disk image had no warnings.

## What we could not confirm

- VirusTotal does not say which file inside the Engine sets off the warnings.
- We read the game loader's source, but we have not rebuilt it to compare with the one in the disk image.
- This was our own check, not an independent security audit.

## Check it yourself

Download Silvex only from the [releases page](https://github.com/zidhuship/silvex/releases). Then run this in Terminal:

```bash
shasum -a 256 ~/Downloads/Silvex.dmg
```

For Silvex 2.0 it should show:

```
86471e82969f0267d58098b07873169937e3dc80fb2d150d5ceb5888c47e1aab
```

For Silvex 2.0.1 it should show:

```
8523af60bbf39f6bb8b9d6db04602c22776403b81c3590c9d05a8041b7c4b78b
```

If it shows anything else, do not open the file. Other versions have their own checksum in `SHA256SUMS.txt` on the releases page.

The source code for the app is in this repository, and the Engine source is attached to the 2.0 release. If you are not comfortable with the warnings, wait and do not install it.

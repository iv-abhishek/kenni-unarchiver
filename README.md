<p align="center"><img src="docs/icon.png" width="128" alt="Kenni Unarchiver icon"></p>

# Kenni Unarchiver

A small, free and open-source macOS app that opens **RAR** archives (and ZIP, 7z, TAR and more), including password-protected ones, and creates password-protected archives. Drop an archive on the window, or double-click it in Finder, and the files appear next to it.

- No ads, no tracking, no network access at all
- Extraction is done by `libarchive` (already part of macOS) and by the open-source [7-Zip](https://www.7-zip.org) engine bundled in the app
- The app's own code is MIT licensed

## What it does

| Format | Open | Open with password | Create | Create with password |
| --- | --- | --- | --- | --- |
| RAR (v4 and v5) | Yes | Yes | Only with RARLAB's `rar` installed | Only with RARLAB's `rar` installed |
| 7z | Yes | Yes | Yes | Yes (AES-256, can also hide file names) |
| ZIP | Yes | Yes | Yes | Yes (AES-256) |
| TAR, TAR.GZ / TGZ, TAR.BZ2, TAR.XZ | Yes | n/a | No | No |
| ISO, CAB, CPIO, CBR, CBZ | Yes | n/a | No | No |

### About creating RAR files

RAR is a proprietary format. Only RARLAB's own `rar` program is allowed to create RAR archives, and it is paid trialware, so this app cannot include it. If you install it yourself (download "RAR for macOS" from [rarlab.com](https://www.rarlab.com/download.htm) and copy the `rar` file into `/usr/local/bin` or `/opt/homebrew/bin`), **RAR** appears as a format in the New Archive window and the app uses your copy. Otherwise use 7z, which is open, compresses better and has the same AES-256 encryption.

## Install

1. Download the latest `.dmg` from [Releases](../../releases).
2. Open it and drag **Kenni Unarchiver** into **Applications**.
3. The first time, right-click the app and choose **Open** (the app is not notarised by Apple yet, so macOS asks once).

Requires macOS 13 (Ventura) or newer. Password-protected RAR / 7z and archive creation use the bundled 7-Zip helper, which is built for Apple silicon; on an Intel Mac, install 7-Zip yourself (`brew install sevenzip`) and the app uses that.

## Use

**Extract**

- **Drag and drop** one or more archives onto the window, or
- click **Choose Archive…**, or
- right-click an archive in Finder → **Open With** → **Kenni Unarchiver**. To make it the default for `.rar`: select a `.rar` file → **Get Info** → **Open with** → Kenni Unarchiver → **Change All…**

If the archive is password-protected, the app asks for the password in its row.

By default files are extracted beside the archive. Tick **Ask where to extract** to pick a folder each time.

How output is named:

- An archive with one item inside gives you that item directly.
- An archive with several items gives you a folder named after the archive.
- Nothing is ever overwritten. If the name is taken you get `Name 2`, `Name 3`, …

**Create**

1. Click **New Archive…** (or press ⌘N).
2. Drop in files and folders, choose **7z**, **ZIP** or (if available) **RAR**.
3. Optionally type a password. For 7z and RAR you can also hide the file names.
4. Click **Create…** and choose where to save.

A password-protected ZIP made here uses AES-256, which Finder's built-in unzip cannot open; the recipient needs 7-Zip, WinRAR, Keka or this app. There is no way to recover a forgotten password.

## Build from source

You need Xcode or the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/iv-abhishek/kenni-unarchiver.git
cd kenni-unarchiver
./scripts/fetch-7zz.sh         # downloads the official 7-Zip helper into Vendor/ (checksum verified)
swift test                     # run the unit tests
./scripts/build-app.sh         # makes build/Kenni Unarchiver.app
./scripts/build-app.sh --dmg   # also makes build/Kenni-Unarchiver-<version>.dmg
```

To sign with your own Developer ID instead of an ad-hoc signature:

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build-app.sh --dmg
```

## How it works

```
Sources/UnarchiverCore     extraction and creation engine (Foundation only, unit tested)
Sources/KenniUnarchiver    SwiftUI app (window, drag and drop, Finder integration)
Tests/UnarchiverCoreTests  tests, with small real RAR / 7z samples
Resources                  Info.plist and app icon
scripts                    build-app.sh, fetch-7zz.sh, make-icon.py
```

- Archives without a password are read by `/usr/bin/bsdtar` (libarchive's command-line tool, part of macOS).
- When a password is involved, or bsdtar cannot read a RAR / 7z / ZIP, the bundled 7-Zip program (`7zz`) takes over. It also creates 7z and ZIP archives.
- Files are first extracted into a hidden temporary folder and only moved into place when extraction succeeds, so a failed or cancelled run leaves nothing behind. New archives are written under a temporary name the same way.

The 7-Zip binary is not stored in this repository. `scripts/fetch-7zz.sh` downloads the official release from [github.com/ip7z/7zip](https://github.com/ip7z/7zip) and refuses to continue if its SHA-256 does not match the pinned value.

## Security notes

- The app makes no network connections.
- Passwords are handed to 7-Zip and `rar` through standard input, so they do not appear in the process list, and they are never written to disk or saved. One exception: without the 7-Zip helper (Intel Mac, no 7-Zip installed), a ZIP password is passed to `bsdtar` as a command-line argument and is briefly visible to other programs running under your own user account.
- Entries that try to escape the destination folder (`../` paths, absolute paths, writes through symlinks) are refused or made harmless by both engines; the test suite checks this for bsdtar.
- Files extracted from a downloaded archive keep the macOS "downloaded from the internet" mark, so Gatekeeper still checks any app inside.
- Decoding by the system's libarchive gets security fixes with macOS updates. The bundled 7-Zip is pinned to a version (currently 26.06); new releases of this app will move the pin forward.

Found a security problem? Please report it privately through the repository's **Security** tab instead of a public issue.

## Limitations

- RAR creation needs RARLAB's `rar` (see above).
- TAR-based archives cannot be created, and there is no browsing inside an archive.
- On Intel Macs the password and creation features need a separately installed 7-Zip.

## Trademarks

RAR and WinRAR are trademarks of win.rar GmbH. This project is independent and is not affiliated with or endorsed by win.rar GmbH or RARLAB, and it does not include RARLAB's `rar` program.

## Credits

- [libarchive](https://www.libarchive.org) and [7-Zip](https://www.7-zip.org) (Igor Pavlov) do the actual decoding and compression. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for their licenses.
- Most sample archives in the tests come from the libarchive test suite.
- The code was written with AI assistance and reviewed and tested by the author.

## License

[MIT](LICENSE) for this project's code. The bundled 7-Zip helper keeps its own license (GNU LGPL with an unRAR restriction); see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

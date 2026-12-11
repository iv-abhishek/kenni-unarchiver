# Third-party software

Kenni Unarchiver's own code is MIT licensed (see `LICENSE`). The app also uses
the programs below. None of their source code is part of this repository.

## 7-Zip (bundled in the app)

- What: the `7zz` console program, version 26.06, unmodified, copied into
  `Kenni Unarchiver.app/Contents/Helpers/7zz` by `scripts/build-app.sh`.
- Used for: opening password-protected RAR, 7z and ZIP archives, and creating
  7z and ZIP archives.
- Copyright (C) 1999-2026 Igor Pavlov.
- License: GNU LGPL 2.1 or later for most of the code, GNU LGPL with the
  "unRAR license restriction" for the RAR decoding code, and BSD 2-clause /
  3-clause licenses for some code. The full text ships inside the app as
  `Contents/Resources/7-Zip-License.txt`.
- The unRAR restriction means the RAR decoding code may not be used to
  re-create the RAR compression algorithm. This app only uses it to extract.
- Source code and downloads: https://www.7-zip.org and https://github.com/ip7z/7zip
- You may replace the bundled `7zz` with your own build of 7-Zip.

## libarchive / bsdtar (part of macOS, not bundled)

- What: `/usr/bin/bsdtar`, which Apple ships with macOS.
- Used for: opening archives that need no password.
- License: BSD 2-clause. https://www.libarchive.org
- A few small sample archives from the libarchive test suite are in
  `Tests/UnarchiverCoreTests/Fixtures` (see the license file there).

## RAR (never bundled)

- Creating RAR archives is only offered when RARLAB's own `rar` program is
  already installed on the Mac (for example in `/opt/homebrew/bin/rar`).
- `rar` is proprietary trialware from win.rar GmbH / RARLAB with its own
  license; this project does not include or distribute it.
- The test files `enc-header.rar` and `enc-data.rar` were created with it.

# Credits

Outside material that ships inside Solid Copy, where it's from, and why
Solid Copy may use it.

## Sparkle (updates)

Solid Copy updates itself with Sparkle (Sources/App/Updates.swift):
https://sparkle-project.org, source at
https://github.com/sparkle-project/Sparkle.

- Version 2.10.1, pinned exactly in project.yml (Swift Package Manager,
  which checks the framework against the checksum Sparkle publishes).
  Added 3 December 2026; maintained, its last change the day before.
- Licence: MIT (copyright Andy Matuschak, Elgato Systems, Kornel
  Lesiński, Mayur Pawashe, C.W. Betts, Petroules Corporation, Big Nerd
  Ranch), with parts under the BSD licence (bsdiff, Colin Percival) and
  an MIT-style one (sais-lite, Yuta Mori). All allow use and
  redistribution, in a GPL-3.0 app too, with their notices kept: the
  whole licence is in Solid Copy's About window (macOS/Credits.html).
- Its helpers are re-signed with the author's Developer ID when Solid
  Copy is signed (tools/sign-app.sh); its code isn't changed.

## The J-38 card picture (macOS/J38Key.jpg)

A photo of a J-38 straight key, offered in Settings > QSL Card ("Use the
J-38 Picture") for anyone without a card picture of their own.

- Photo by Lou Sander, released by him into the public domain, worldwide
  ("Lou Sander grants anyone the right to use this work for any purpose,
  without any conditions").
- Source: Wikimedia Commons, File:J38TelegraphKey.jpg
  (https://commons.wikimedia.org/wiki/File:J38TelegraphKey.jpg), first
  uploaded to the English Wikipedia.
- Downloaded 17 November 2026: 320 by 240 pixels, 55,510 bytes, SHA-1
  2fee837117e275c3f8d9afb60c6fe3604217525b (matching Commons' record).
- No credit is required, so cards carry none; it's given here because
  it's fair.

## Band conditions from HAMQSL.com (fetched, not shipped)

Speech > Band Conditions… reads N0NBH's (Paul L Herrman's) solar data
feed, https://www.hamqsl.com/solarxml.php, when you ask: solar flux, A
and K indexes, geomagnetic field, noise, and his estimate of each band
by day and night. Nothing of his ships inside Solid Copy.

- His page (https://www.hamqsl.com/solar.html, read 22 November 2026)
  offers the feed for others' use and asks for credit: "Credit to
  HAMQSL.com would be appreciated." Every Band Conditions window ends
  "From HAMQSL.com, N0NBH".
- It asks for no more than hourly updates, "the update period for the
  flux parameters", so Solid Copy fetches it at most once an hour.
- The page says the feeds may stop if his provider objects; Solid Copy
  then says it couldn't get them, with the last figures it has.

With thanks to N0NBH.

## Space weather from NOAA (fetched, not shipped)

When HAMQSL.com can't be reached, Band Conditions… shows NOAA's Space
Weather Prediction Center figures instead: the 10.7 cm solar flux
(https://services.swpc.noaa.gov/products/summary/10cm-flux.json) and the
planetary K index
(https://services.swpc.noaa.gov/products/noaa-planetary-k-index.json).
They're US government work, in the public domain, free for any use; the
window names NOAA as the source anyway.

## Hamlib (not shipped with Solid Copy)

Solid Copy doesn't ship Hamlib. Its built-in driver talks to Kenwood and
Elecraft radios directly. For other radios, you run hamlib's rigctld
yourself, from Homebrew or hamlib's own instructions, and choose
"Hamlib NET rigctl" in Settings > Radio. Solid Copy's own source code is
GPL-3.0; Hamlib's licence (GPL-2.0-or-later for rigctld, LGPL for its
library) applies to Hamlib itself, which isn't part of Solid Copy.
Hamlib's source code is at https://github.com/Hamlib/Hamlib.
The built-in driver's list of Kenwood ID answers and Elecraft models, and
the TS-890S and TS-990S settings (attenuator levels, AGC numbers), were
looked up in Hamlib's drivers (rigs/kenwood: kenwood.c, elecraft.c,
ts890s.c, ts990s.c, November 2026). They're facts about the radios, written
in Solid Copy's own code; no Hamlib code is copied.
When Solid Copy shipped a copy of rigctld (up to v1.2), Hamlib's
maintainers were asked (Hamlib-developer mailing list, 19 November 2026):
a maintainer saw no issue, and asked for a mention and link back to
Hamlib. Solid Copy's Read Me and its Help give that link.

With thanks to the Hamlib project and its contributors:
https://hamlib.github.io/

## Ideas from llog

Some of Solid Copy's contest features were suggested by reading the
README of llog, a contest logger for the Linux terminal
(https://github.com/purple-tentacle/llog, 29 November 2026): points by
where a station is, multipliers per band, Cabrillo category lines from
the contest file, filling in the exchange from earlier contacts and the
country's zone, and the extra dupe rules. They're ideas only: llog has
no licence, so none of its code is used, and Solid Copy's are its own.

## SwiftGtk (Linux app only, not in the Mac app)

The Linux version's windows use SwiftGtk, a Swift binding for GTK 4.

- Source: https://github.com/rhx/SwiftGtk (branch gtk4)
- Licence: BSD-2-Clause. Copyright (c) 2016-2022 Rene Hexel. The licence
  asks that its copyright notice and conditions stay with any copy of the
  source, and with binaries too. The Linux app must ship that licence text
  with it when it's distributed.
- It is built with GTK 4 from the Ubuntu packages (libgtk-4-dev), which
  are LGPL; Solid Copy links to GTK, it doesn't copy it.

Thanks to Rene Hexel and the GTK project: https://www.gtk.org/

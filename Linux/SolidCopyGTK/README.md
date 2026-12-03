# Solid Copy for Linux (GNOME, Ubuntu)

The Linux version of Solid Copy. It shares its log, contact and file code
with the Mac app (the core in the repo root) and uses GTK 4 for its windows.
This folder is the Linux app only; the Mac app builds from the repo root.

## What to expect

This is an early preview, for trying and for feedback, not yet for your
real log:

- One window: the logging form. Fill in a contact and log it.
- No callsign lookups, radio, uploads or log list yet. Those come next,
  shaped by what you tell us you need.
- Not yet checked with the Orca screen reader. Labels are set for it,
  but how it reads hasn't been tried.
- Built and tried on Ubuntu 26.04 with GNOME. Ubuntu 24.04 may work too,
  but hasn't been tried.

Feedback, problems and ideas: sc_feedback@icloud.com, or an issue at
https://github.com/Scott-H5/solid-copy/issues.

## Build and run on Ubuntu 26.04

Install Swift and the packages (once):

```bash
sudo apt update
sudo apt install -y swiftlang
sudo apt install -y git pkg-config libgtk-4-dev libatk1.0-dev libxml2-dev \
    libgraphene-1.0-dev libgirepository1.0-dev gir1.2-glib-2.0 \
    gir1.2-gtk-4.0 gir1.2-graphene-1.0 gir1.2-atk-1.0 libsqlite3-dev \
    libsecret-tools
```

Get Solid Copy's code, and go to this folder:

```bash
git clone https://github.com/Scott-H5/solid-copy.git
cd solid-copy/Linux/SolidCopyGTK
```

Then build and run it:

```bash
swift run
```

To get a newer version later, run `git pull` in the same folder, then
`swift run` again.

The first build takes several minutes: it downloads SwiftGtk and generates
its GTK bindings. Later builds are quick.

## Using it

- Fill in the fields and press **Log contact**. The status line says whether
  the contact was saved.
- Time is UTC, typed as `2026-12-01 14:30`.
- Quit with **Ctrl+Q**, or close the window.

The log is in `~/.local/share/solid-copy/log.sqlite`.

## Licences

Solid Copy is under the licence in the repo root. SwiftGtk (BSD-2-Clause)
and GTK (LGPL) are listed in docs/CREDITS.md.

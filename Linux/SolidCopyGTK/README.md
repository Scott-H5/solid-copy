# Solid Copy for Linux (GNOME, Ubuntu)

The Linux version of Solid Copy. It shares its log, contact and file code
with the Mac app (the core in the repo root) and uses GTK 4 for its windows.
This folder is the Linux app only; the Mac app builds from the repo root.

## Build and run on Ubuntu 26.04

Install the packages (once):

```bash
sudo apt update
sudo apt install -y git pkg-config libgtk-4-dev libatk1.0-dev libxml2-dev \
    libgraphene-1.0-dev libgirepository1.0-dev gir1.2-glib-2.0 \
    gir1.2-gtk-4.0 gir1.2-graphene-1.0 gir1.2-atk-1.0 libsqlite3-dev \
    libsecret-tools
```

Then, from this folder:

```bash
swift run
```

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

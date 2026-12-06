# Review Cleaner

A small broom in the Omarchy bar that opens a review-first disk cleanup card.
Nothing is deleted until you have seen the exact candidate paths and confirmed
them in a second modal.

![Review Cleaner preview](preview.png)

## Features

- Four tabs: **Pacman Cache**, **Journal**, **Trash**, and **User Cache**.
- Each tab shows the total size that a cleanup would free, the candidate paths
  with their sizes, and a large **Review & Clean** button.
- The button opens a confirmation modal listing the exact paths. Only the
  confirm action starts a cleanup.
- Scans are read-only and run through `Quickshell.Io.Process`; the widget does
  not use `bar.run()` for data collection.
- No network access, telemetry, or persisted game/history data.

## What each tab does

### Pacman Cache

Runs `paccache -d -vv` (dry-run) and lists the package archives that `paccache`
would prune with its default keep policy. **v1 is report-only:** the
confirmation modal lists the candidates, but no package files are deleted.

### Journal

Runs `journalctl --disk-usage`, then previews the oldest archived journal files
that would be removed to reach the 50 MB target. Confirming runs:

```sh
pkexec /usr/bin/journalctl --vacuum-size=50M
```

`journalctl` has no true dry-run for `--vacuum-size`, so the preview is a
best-effort list of archived files (active journals are excluded). The actual
vacuum may free a slightly different set of whole journal files. A PolicyKit
authentication prompt appears only after you confirm cleanup. If authentication
is unavailable or declined, the UI reports the failure and does not claim
cleanup succeeded. Active journals remain in use. The plugin never invokes
`sudo`.

### Trash

Lists the top-level entries in `~/.local/share/Trash/files` with their recursive
sizes. Confirming removes those exact entries and their matching
`~/.local/share/Trash/info/*.trashinfo` records. It does not touch anything
outside the Trash directory.

### User Cache

Lists the top-level entries under `~/.cache` with their recursive sizes and
reports the total. Two directories are always excluded:

- `~/.cache/omarchy`
- `~/.cache/quickshell`

Nested cache files are summarized inside each top-level entry rather than
enumerated one by one. Confirming removes the listed top-level entries; the two
excluded directories and `~/.cache` itself are never removed.

## Requirements

- Omarchy 4.5+ with the shell plugin system.
- Bash and GNU coreutils (`du`, `find`, `stat`, `sort`).
- `paccache` from `pacman-contrib` for the Pacman tab.
- `journalctl` from systemd for the Journal tab.
- `pkexec` and a working PolicyKit authentication agent for confirmed Journal
  cleanup.
- A Nerd Font is recommended for the broom glyph.

No packages are downloaded at runtime.

## Install

Install the published plugin with:

```bash
omarchy plugin add https://github.com/Aashutosh31/omarchy-review-cleaner.git --enable
```

Choose a bar location when prompted. To remove it:

```bash
omarchy plugin remove aashutosh31.reviewcleaner
```

## Safety model

- The backend script validates every deletion path against the category root
  before using `rm`. Paths are passed as arguments, never interpolated into a
  shell string.
- Trash cleanup is limited to direct children of the Trash `files` directory.
- Cache cleanup is limited to direct children of `~/.cache`, with
  `omarchy` and `quickshell` skipped by name.
- Pacman cleanup never deletes in v1.
- Journal cleanup uses a fixed `pkexec /usr/bin/journalctl --vacuum-size=50M`
  command only after explicit confirmation; PolicyKit handles authentication.
  It does not use `sudo` or remove arbitrary journal files.
- The widget does not call `bar.run()` for scans or cleanup.
- All dynamic text is rendered as `Text.PlainText`.

## Local validation

```bash
omarchy plugin validate .
qmllint -I "$OMARCHY_PATH/shell" ./*.qml
bash -n scripts/cleaner-backend.sh
```

The backend can be tested without deleting anything:

```bash
bash scripts/cleaner-backend.sh scan pacman
bash scripts/cleaner-backend.sh scan journal
bash scripts/cleaner-backend.sh scan trash
bash scripts/cleaner-backend.sh scan cache
```

## License

MIT. See `LICENSE`.

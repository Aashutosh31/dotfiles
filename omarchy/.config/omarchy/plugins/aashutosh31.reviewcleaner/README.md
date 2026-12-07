# Review Cleaner

A small broom in the Omarchy bar that opens a review-first disk cleanup card.
Nothing is deleted until you have seen the exact candidate paths and confirmed
them in a second modal.

![Review Cleaner preview](preview.png)

## Features

- Four tabs: **Pacman Cache**, **Journal**, **Trash**, and **User Cache**.
- Each tab shows the total size that a cleanup would free, the candidate paths
  with their sizes, and a large **Review & Clean** button.
- The button opens a confirmation modal listing the exact paths. Cleanup sends
  that reviewed snapshot to the backend, including a fingerprint of every
  descendant of each directory, and deletes only content that still matches.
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
sizes. Confirming removes only the exact entries that were listed and whose
full tree still matches the reviewed snapshot (paths, types, sizes, inodes,
mtime, and ctime), plus their matching
`~/.local/share/Trash/info/*.trashinfo` records. Anything added to the Trash or
changed inside an entry after the list was built is left alone. It does not
touch anything outside the Trash directory.

### User Cache

Lists the top-level entries under `~/.cache` with their recursive sizes and
reports the total. Two directories are always excluded:

- `~/.cache/omarchy`
- `~/.cache/quickshell`

Nested cache files are summarized inside each top-level entry rather than
enumerated one by one. Confirming removes only the exact top-level entries
whose full tree still matches the reviewed snapshot (paths, types, sizes,
inodes, mtime, and ctime); the two excluded directories, `~/.cache` itself, and
anything added or changed after the list was built are never removed.

## Requirements

- Omarchy 4.5+ with the shell plugin system.
- Bash and GNU coreutils/findutils (`du`, `find`, `stat`, `sort`, `sha256sum`,
  `xargs`, `mktemp`).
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

- The backend script validates every path against the category root before
  deleting anything. Paths are passed as arguments, never interpolated into a
  shell string.
- Trash and cache cleanup receive the reviewed snapshot (path, size, inode, and
  a SHA-256 fingerprint of every descendant's path, type, size, inode, mtime,
  and ctime) from the widget. The backend recomputes the fingerprint and
  refuses the entry if anything changed, including replaced children, in-place
  writes, restored mtimes, or additions that keep the aggregate size the same.
- Reviewed directories are not removed with `rm -rf`. The backend enumerates
  and verifies the tree, then deletes exactly that record list, children before
  parents. Content that appears after the record list is captured is not in the
  deletion list, and its parent directory cannot be removed, so it survives.
- Every entry is re-checked against the device, inode, type, size, mtime, and
  ctime recorded in that same enumeration immediately before it is removed. A
  file or symlink replaced at a reviewed path is preserved, not deleted.
- Trash cleanup is limited to direct children of the Trash `files` directory.
- Cache cleanup is limited to direct children of `~/.cache`, with
  `omarchy` and `quickshell` skipped by name.
- Tree verification and deletion do not cross filesystem boundaries.
- Verification is metadata-based and runs immediately before deletion; file
  contents are not hashed. A process that rewrites the same reviewed path in
  the instant between verification and removal cannot be detected from Bash,
  but no path outside the reviewed list is ever deleted.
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

Cleanup for Trash and User Cache accepts only a reviewed snapshot:

```text
cleaner-backend.sh clean <trash|cache> <path> <size> <inode> <tree> [...]
```

The backend refuses entries that are not direct children of the category root,
are excluded by name, no longer exist, or no longer match the reviewed inode or
full-tree SHA-256 fingerprint. Journal and Pacman cleanup take no path list.

## License

MIT. See `LICENSE`.

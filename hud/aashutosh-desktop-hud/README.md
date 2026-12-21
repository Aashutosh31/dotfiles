# AASHUTOSH Desktop HUD

An interactive Quickshell layer for Omarchy on Hyprland, designed by Aashutosh. It leaves your wallpaper and bar in place. The layer follows the focused monitor, scales from a 1920×1080 layout and unloads when the workspace has a window.

- Hover over the reactor to spin its rings. Click it to open the optional [Command Center](../#command-center).
- Search installed apps, shortcuts and local files. Type `/` before a filename for files only. Use ↑/↓ and Enter to choose, Esc to cancel.
- Control an MPRIS player, see local cover art and check CPU, memory, disk, battery and temperature. Available meters depend on hardware.

The artwork is pre-rendered. The hover animation runs at about 15 fps. The [sampler](ui/stats) checks most readings every five seconds and disk usage once a minute while visible.

## Try it

From the repository root, in an Omarchy session with `qs`, Hyprland, UWSM, Bash, GNU coreutils and JetBrainsMono Nerd Font:

```bash
cd hud/aashutosh-desktop-hud
HUD_PREVIEW=1 QT_QUICK_BACKEND=software qs -n -p "$PWD/ui"
```

Switch to an empty workspace. Preview mode uses a plain background and sample readings. It disables launches, app enumeration in search, file queries, media display and dictation. Return to the terminal and press Ctrl+C to quit. For the live version:

```bash
QT_QUICK_BACKEND=software qs -n -p "$PWD/ui"
```

The live version needs `fd` for file search and `gtk-launch` for graphical apps. Edit the `actions` list in [shell.qml](ui/shell.qml) to match your folders and apps. Some buttons expect Spotify, `btop`, Omarchy's agent picker or a separately installed Command Center. The mic calls Superwhisper on click if installed; check its processing settings before use.

## Start at login (optional)

Stop the manual instance first. From this directory, check that both destinations are unused. These commands refuse to replace an existing installation.

```bash
(
  set -e
  dest="$HOME/.local/share/desktop-hud"
  unit="$HOME/.config/systemd/user/desktop-hud.service"
  mkdir -p "$HOME/.local/share" "$HOME/.config/systemd/user"
  for path in "$dest" "$unit"; do
    if [ -e "$path" ] || [ -L "$path" ]; then echo "Already exists: $path"; exit 1; fi
  done
  mkdir "$dest"
  cp -R ui art.py "$dest/"
  cp desktop-hud.service "$unit"
  systemctl --user daemon-reload
  systemctl --user enable --now desktop-hud.service
)
```

Use `systemctl --user stop desktop-hud` to hide it and `systemctl --user start desktop-hud` to bring it back. No shortcut is assigned automatically.

## Personalize it

The included PNGs work as shipped. To change the reactor label, run `python3 art.py --label ORBIT` in the directory containing your active `ui/` folder. This regenerates the artwork using Python 3, ImageMagick, `rsvg-convert` and JetBrainsMono Nerd Font. Restart the HUD to reload it. Button captions and icons are in [art.py](art.py); keep them in sync with the actions in QML.

## Privacy and removal

Live meters read local kernel counters. Search passes typed filenames to `fd` under your home directory. Results, media titles, notifications and other desktop windows can be visible in recordings. Review captures before sharing. The HUD doesn't upload readings or bundle a machine profile.

To undo the optional login setup, run `systemctl --user disable --now desktop-hud.service`, remove only the `~/.config/systemd/user/desktop-hud.service` and `~/.local/share/desktop-hud/` you created above, then run `systemctl --user daemon-reload`.

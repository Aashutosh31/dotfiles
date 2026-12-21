# Reactor HUD

[AASHUTOSH Desktop HUD](aashutosh-desktop-hud/) · [Plymouth splash and update hook](plymouth/) · [Desktop](#desktop) · [Ghostty](#ghostty) · [Design previews](#design-previews)

The [interactive wallpaper layer](aashutosh-desktop-hud/) adds the reactor, search, shortcuts, system meters and media controls to empty workspaces. It runs independently of the bar and the Command Center shown below.

![Command Center with sample readings](previews/center.webp)

Pick the parts you want. The commands below start in `hud/` and don't require the main dotfiles installer. For **boot, disk unlock and shutdown**, go straight to the [Plymouth guide](plymouth/).

## Desktop

![Minimal HUD widget details](previews/minimal-hud-details.webp)

The bar uses existing Omarchy widgets for clicks and data. The menu keeps your own entries and the Apps grid uses the shared menu colors. The exact widgets depend on your layout. The clock, workspace numbers and collapsible tools shown above use [additional plugins](../omarchy/.config/omarchy/plugins/).

These plugins target the Quickshell edition of Omarchy. Check that `omarchy plugin list` includes `omarchy.bar` and `omarchy.menu`. Back up `~/.config/omarchy/shell.json` and `shell.toml` first. Install while unlocked. If a destination already exists, compare the files before updating it.

### Command Center

Requires Quickshell (`qs`), Python 3 and JetBrainsMono Nerd Font. Run the overlay directly from this checkout to preview it. Press Escape to close.

```bash
qs -p "$PWD/command-hud/center"
```

The meters read local kernel counters while open. Try `files`, `network`, `volume 40` or `play music`. Volume uses `wpctl`. Tasks and Media require the corresponding bar plugins. The microphone button uses Superwhisper if installed in `~/.local/bin`. The title and emblem are artwork in `command-hud/center/base.png`.

To keep it, copy the folder and bind `~/.local/share/command-hud/toggle` to a free shortcut. The small bar launcher below uses that same path.

```bash
mkdir -p ~/.local/share
cp -rn command-hud ~/.local/share/
```

### Bar, menu and launcher

<img src="previews/hud-menu-preview.webp" alt="Reactor menu" width="240" align="right" />

Review the [shell palette](shell.toml) and merge the desired sections into `~/.config/omarchy/shell.toml`. Replace matching keys instead of duplicating TOML sections. `[menu]` also styles Apps, clipboard and emoji pickers.

```bash
for dir in plugins/*; do omarchy plugin validate "$dir" || break; done
```

If validation succeeds, copy the plugins and activate the parts you want:

```bash
mkdir -p ~/.config/omarchy/plugins
cp -rn plugins/. ~/.config/omarchy/plugins/
omarchy-shell shell rescanPlugins
omarchy bar use aashutosh31.minimal-hud
omarchy plugin enable aashutosh31.menu
omarchy bar put aashutosh31.command-center --section right
```

The `aashutosh31.*` names are plugin IDs. Keep them as written. The menu and bar are local copies, so review compatibility after shell updates. If Omarchy still shows cached visuals, use `omarchy restart shell` while unlocked.

To undo, restore your saved shell files, remove only the plugin folders you added, and reload the unlocked shell. Remove the optional launcher binding before removing `~/.local/share/command-hud`.

<br clear="both" />

## Ghostty

![Ghostty terminal sample](previews/ghostty-hud-preview.webp)

The static shader draws brackets and a waveform in the padding. It uses no animation loop. Copy the files below, then add the include **after** any other theme includes in your active Ghostty config.

```bash
mkdir -p ~/.config/ghostty
cp -n ghostty/hud* ~/.config/ghostty/
```

```ini
config-file = "~/.config/ghostty/hud.conf"
```

For the optional one-line prompt, install Starship and set `STARSHIP_CONFIG="$HOME/.config/ghostty/hud-prompt.toml"` with `export` before your existing Starship initialization in your shell profile. Scope it to `TERM_PROGRAM=ghostty` if you use other terminals. Run `ghostty +validate-config`, then open a fresh window. Delete the include and any prompt override to revert.

## Design previews

| Centered login concept | Side-panel lock concept |
| --- | --- |
| ![Reactor login](previews/login-reactor.webp) | ![Side panel](previews/login-side-panel.webp) |

These two mockups illustrate separate screens. The kit leaves greetd, PAM, autologin and the session lock alone. The previews use sample values; no live session configuration or boot images are included.

The bar, menu and Plymouth script adapt [Omarchy](https://github.com/omacom/omarchy) components under the [upstream license](LICENSE.omarchy). The [wallpaper](../wallpapers/wallhaven.png) is shared with the main dotfiles.

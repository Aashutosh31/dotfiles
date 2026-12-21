# Reactor HUD for Plymouth

| Disk unlock | Shutdown / reboot |
| --- | --- |
| ![Disk unlock preview](../previews/unlock.webp) | ![Shutdown preview](../previews/shutdown.webp) |

Plymouth draws the early boot screen on some Omarchy installations. This theme changes its artwork and keeps the existing password field, dots and progress bar. The reactor is static. A separate, optional pacman hook reapplies it after `omarchy-settings` updates.

**Check your boot stack first.** Some Omarchy installations use `omarchy-splash` for early boot. This kit does not switch boot stacks. The login greeter after logout and the desktop lock screen are also separate.

## 1. Get the artwork

No full dotfiles install needed. With a fresh checkout:

```bash
git clone --depth 1 --filter=blob:none --sparse https://github.com/Aashutosh31/dotfiles.git
cd dotfiles
git sparse-checkout set hud wallpapers
cd hud/plymouth
```

If you already have the repo, start in `hud/plymouth`. You need Python 3, ImageMagick (`magick`) and librsvg (`rsvg-convert`). JetBrainsMono Nerd Font matches the previews.

```bash
python3 reactor.py
# Optional: substitute your own wallpaper and a short label
python3 reactor.py --label "ORBIT" --wallpaper "$HOME/Pictures/sky.png"
```

Inspect `build/wallpaper.png` and `build/shutdown.png` before installing. The default label is `OMARCHY`. Output is 1920×1080, scaled to fill the display. Other aspect ratios can stretch the artwork. You can also supply your own two PNGs with those filenames. Leave room for the password prompt just below the center. **Anything in these images is visible before sign-in and may be readable from the boot partition.**

## 2. Check compatibility

For an existing Omarchy Plymouth setup with `lsinitcpio`, `plymouth-set-default-theme`, `omarchy boot rebuild`, the stock `/usr/share/plymouth/themes/omarchy` assets and `/var/lib/omarchy/login/shutdown.png`. Identify the image your current boot entry actually loads. A common Limine example:

```bash
image=/boot/EFI/Linux/omarchy_linux.efi
python3 -I manage.py check "$image"
```

`check` reads the selected image's build configuration and makes no changes. If it fails, stop. Confirm your current mkinitcpio configuration still uses `plymouth`, especially after a migration. The check cannot determine which boot entry you selected, verify signing keys or guarantee the next boot. Check free space, keep a working recovery entry or live USB, and verify your Secure Boot signing setup if applicable.

## 3. Install only if the check passes

Review [manage.py](manage.py) and [omarchy.script](omarchy.script). Choose **one** command:

```bash
sudo python3 -I manage.py install "$image"
# OR, to also enable the update hook:
sudo python3 -I manage.py install "$image" --hook
```

This creates `/usr/share/plymouth/themes/reactor-hud/`, records the prior theme name and shutdown image under `/var/lib/reactor-hud/`, selects the new theme, installs the shutdown image and runs `omarchy boot rebuild` for installed kernels. The stock theme remains in place. It doesn't change the desktop wallpaper or disk encryption settings.

The optional `/etc/pacman.d/hooks/99-reactor-hud.hook` runs a root-owned copy of the helper, independent of your checkout. It reselects this theme and rebuilds after `omarchy-settings` installs or upgrades. Restore before switching themes or migrating boot stacks. Avoid running multiple splash restoration hooks.

Verify before restarting:

```bash
plymouth-set-default-theme
lsinitcpio "$image" | grep 'themes/reactor-hud/'
```

Expect `reactor-hud` and the theme assets. Check each boot entry you use. If the rebuild or verification fails, **do not reboot** until you have restored and verified a working boot image.

## Rollback

```bash
sudo python3 -I /var/lib/reactor-hud/manage.py restore
```

This removes the kit's unchanged hook, reselects the saved theme, restores the previous shutdown image and rebuilds before removing the kit. If a rebuild fails, check the output and fix the cause before trying again. Keep the previous theme installed until rollback completes. To change the artwork, restore, regenerate and reinstall.

For contributors: `python3 -B test_manage.py` tests installation, refusal and rollback using temporary files and mocked boot commands. These tests do not boot a machine.

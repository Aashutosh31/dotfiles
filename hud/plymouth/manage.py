"""Install a separate Plymouth theme on Omarchy systems already using Plymouth."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

source = Path(__file__).resolve().parent
themes = Path("/usr/share/plymouth/themes")
theme = themes / "reactor-hud"
state = Path("/var/lib/reactor-hud")
shutdown = Path("/var/lib/omarchy/login/shutdown.png")
hook = Path("/etc/pacman.d/hooks/99-reactor-hud.hook")
stock_files = ("bullet.png", "entry.png", "lock.png", "logo.png",
               "progress_bar.png", "progress_box.png")
art_files = ("wallpaper.png", "shutdown.png")
hook_text = """[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = omarchy-settings

[Action]
Description = Restore Reactor HUD splash and rebuild Omarchy boot images
When = PostTransaction
Exec = /usr/bin/python3 -I /var/lib/reactor-hud/manage.py refresh
"""


def run(*args):
    subprocess.run(args, check=True)


def check_boot(image):
    config = subprocess.check_output(["lsinitcpio", "-c", image], text=True)
    hooks = re.findall(r"^HOOKS=\(([^)]*)\)", config, re.M)
    names = hooks[-1].replace('"', '').replace("'", "").split() if hooks else []
    if "plymouth" not in names or "omarchy-splash" in names:
        raise SystemExit("No supported Plymouth hook in this image. Leaving boot untouched.")


def copy(src, dst):
    """Publish a regular file atomically, without inheriting source ownership."""
    with tempfile.TemporaryDirectory(dir=dst.parent) as folder:
        tmp = Path(folder) / "new"
        shutil.copyfile(src, tmp)
        tmp.chmod(0o644)
        tmp.replace(dst)


def rebuild():
    kernels = sorted({p.read_text().strip() for p in Path("/usr/lib/modules").glob("*/pkgbase")})
    if not kernels:
        raise RuntimeError("No installed kernels found")
    run("omarchy", "boot", "rebuild", *kernels)


def apply(name, image):
    run("plymouth-set-default-theme", name)
    copy(image, shutdown)
    rebuild()


def restore():
    previous = (state / "previous").read_text().strip()
    if hook.exists() and hook.read_text() == hook_text:
        hook.unlink()
    apply(previous, state / "shutdown.png")
    # Remove only the files this kit installed, after the old images build.
    for name in (*stock_files, *art_files, "omarchy.script", "reactor-hud.plymouth"):
        (theme / name).unlink(missing_ok=True)
    theme.rmdir()
    for name in ("previous", "shutdown.png", "manage.py"):
        (state / name).unlink(missing_ok=True)
    state.rmdir()


def install(with_hook):
    for path in (state, theme, hook, hook.with_name("99-omarchy-wallpaper-splash.hook")):
        if path.exists() or path.is_symlink():
            raise SystemExit(f"Already exists: {path}. Check the previous install first.")
    if shutdown.is_symlink() or not shutdown.is_file():
        raise SystemExit("Expected an existing Omarchy shutdown.png")
    previous = subprocess.check_output(["plymouth-set-default-theme"], text=True).strip()
    if not re.fullmatch(r"[A-Za-z0-9_+-]+", previous) or not (themes/previous/(previous+".plymouth")).is_file():
        raise SystemExit("Cannot identify a restorable Plymouth theme")
    files = [themes/"omarchy"/n for n in stock_files]
    files += [source/"build"/n for n in art_files]
    files += [source/"omarchy.script", source/"reactor-hud.plymouth"]
    for file in files:
        if file.is_symlink() or not file.is_file():
            raise SystemExit(f"Missing or linked input: {file}")
    state.mkdir(mode=0o700)
    created_theme = False
    try:
        copy(shutdown, state/"shutdown.png")
        (state/"previous").write_text(previous)
        copy(source/"manage.py", state/"manage.py")
        theme.mkdir()
        created_theme = True
        for file in files:
            copy(file, theme/file.name)
    except Exception:
        if created_theme:
            shutil.rmtree(theme)
        shutil.rmtree(state)
        raise
    try:
        apply(theme.name, theme/"shutdown.png")
        if with_hook:
            hook.parent.mkdir(parents=True, exist_ok=True)
            with hook.open("x") as f:
                f.write(hook_text)
    except (Exception, KeyboardInterrupt):
        print("Installation failed. Restoring the previous theme; verify before reboot.", file=sys.stderr)
        restore()
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    for action in ("check", "install"):
        sub = commands.add_parser(action)
        sub.add_argument("image", type=Path)
        if action == "install":
            sub.add_argument("--hook", action="store_true")
    commands.add_parser("restore")
    commands.add_parser("refresh")
    args = parser.parse_args()
    if args.action != "check" and os.geteuid() != 0:
        parser.error("install, refresh and restore require root")
    os.environ["PATH"] = "/usr/bin:/bin"
    if args.action in ("check", "install"):
        check_boot(args.image.resolve(strict=True))
        if args.action == "check":
            print("Plymouth hook found. No changes made.")
            sys.exit()
    os.umask(0o022)
    if args.action == "install":
        install(args.hook)
    elif args.action == "restore":
        restore()
    elif (state/"previous").is_file() and (theme/"shutdown.png").is_file():
        apply(theme.name, theme/"shutdown.png")
    else:
        parser.error("No installed Reactor HUD found")


if __name__ == "__main__":
    main()

"""Exercise the file operations with temporary paths and simulated boot commands."""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import manage


class Installer(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        base = Path(tmp.name)
        themes = base/"themes"
        sandbox = patch.multiple(manage, source=base, themes=themes, theme=themes/"reactor-hud",
                                 state=base/"state", hook=base/"hooks/test.hook",
                                 shutdown=base/"shutdown.png")
        sandbox.start()
        self.addCleanup(sandbox.stop)
        for name in ("omarchy", "prior"):
            (themes/name).mkdir(parents=True)
            (themes/name/(name+".plymouth")).touch()
        for name in manage.stock_files:
            (themes/"omarchy"/name).touch()
        (base/"build").mkdir()
        for name in manage.art_files:
            (base/"build"/name).write_bytes(b"new")
        for name in ("manage.py", "omarchy.script", "reactor-hud.plymouth"):
            (base/name).touch()
        manage.shutdown.write_bytes(b"old")
        for mocker in (patch.object(manage.subprocess, "check_output", return_value="prior\n"),
                       patch.object(manage, "run"), patch.object(manage, "rebuild")):
            mocker.start()
            self.addCleanup(mocker.stop)

    def check_restored(self):
        manage.run.assert_called_with("plymouth-set-default-theme", "prior")
        self.assertEqual(manage.shutdown.read_bytes(), b"old")
        for path in (manage.state, manage.hook, manage.theme):
            self.assertFalse(path.exists())

    def test_hook_and_restore(self):
        manage.install(True)
        self.assertEqual(manage.shutdown.read_bytes(), b"new")
        self.assertEqual(manage.hook.read_text(), manage.hook_text)
        with self.assertRaises(SystemExit):
            manage.install(True)
        manage.restore()
        self.check_restored()

    def test_failed_rebuild(self):
        manage.rebuild.side_effect = [RuntimeError("disk full"), None]
        with self.assertRaises(RuntimeError):
            manage.install(False)
        self.check_restored()

    def test_check(self):
        for value in ["base omarchy-splash", "plymouth omarchy-splash", "base"]:
            manage.subprocess.check_output.return_value = f"HOOKS=({value})"
            with self.assertRaises(SystemExit):
                manage.check_boot("test")
        manage.subprocess.check_output.return_value = "HOOKS=(base plymouth encrypt)"
        manage.check_boot("test")


if __name__ == "__main__":
    unittest.main()

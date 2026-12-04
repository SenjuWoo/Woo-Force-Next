"""install_check.py: a character whose def names a file that is not there must be reported (the engine
panics on it while loading the select list); state files may be answered by a ZSS twin in data/."""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / "woo" / "tools" / "install_check.py"


class InstallCheck(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        files = {
            "data/select.def": "[Characters]\r\nchars_fix/Kiln/Kiln.def\r\nrandomselect\r\nAsh\r\n[ExtraStages]\r\n",
            "data/common1.cns.zss": "",
            "chars_fix/Kiln/Kiln.def": "[Files]\r\nsprite = ../../chars/Kiln/WAV.dat\r\ncns = ../../chars/Kiln/HUB.part\r\n"
                                       "stcommon = common1.cns\r\npal1 = gone.act\r\n",
            "chars/Kiln/WAV.dat": "x",
            "chars/Kiln/HUB.part": "x",
            "chars/Ash/Ash.def": "[Files]\ncmd = Ash.cmd\nst = Ash.cns ; comment\n",
            "chars/Ash/Ash.cmd": "x",
            "chars/Ash/Ash.cns": "x",
        }
        for name, text in files.items():
            p = self.root / name
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(text.encode("utf-8"))

    def run_tool(self):
        return subprocess.run([sys.executable, str(TOOL), "--root", str(self.root)], check=False, capture_output=True,
                              text=True)

    def test_complete_install_passes(self):
        r = self.run_tool()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("2 characters, 0 missing", r.stdout)

    def test_deleted_state_file_is_reported(self):
        (self.root / "chars/Kiln/HUB.part").unlink()
        r = self.run_tool()
        self.assertEqual(r.returncode, 1)
        self.assertIn("MISSING chars_fix/Kiln/Kiln.def: cns = ../../chars/Kiln/HUB.part", r.stdout)
        self.assertNotIn("gone.act", r.stdout)  # palettes are not required

    def test_missing_def_is_reported(self):
        (self.root / "chars/Ash/Ash.def").unlink()
        r = self.run_tool()
        self.assertEqual(r.returncode, 1)
        self.assertIn("MISSING chars/Ash/Ash.def: def", r.stdout)


if __name__ == "__main__":
    unittest.main()

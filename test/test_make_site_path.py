"""Keep shell metacharacters in site paths as data in Make recipes."""

import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


class MakeSitePathTests(unittest.TestCase):
    def test_site_path_redirection_does_not_create_a_file(self):
        make = shutil.which("make")
        if make is None:
            self.fail("make is required for the Makefile path regression test")

        with tempfile.TemporaryDirectory(prefix="k18-make-path-") as temp:
            root = Path(temp)
            site = root / "site;>marker;"
            site.mkdir()
            marker = root / "marker"

            result = subprocess.run(
                [
                    make,
                    "-C",
                    str(root),
                    "-f",
                    str(ROOT / "Makefile"),
                    f"SITE={site}",
                    "B=build",
                    "build/site.conf",
                ],
                capture_output=True,
                text=True,
                check=False,
            )

            self.assertFalse(marker.exists(), result.stdout + result.stderr)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertTrue((root / "build" / "site.conf").is_file())


if __name__ == "__main__":
    unittest.main()

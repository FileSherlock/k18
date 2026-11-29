"""Keep shell metacharacters in site paths as data in Make recipes."""

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


class MakeSitePathTests(unittest.TestCase):
    def test_site_glob_is_not_expanded_by_make_recipes(self):
        make = shutil.which("make")
        if make is None:
            self.fail("make is required for the Makefile path regression test")

        with tempfile.TemporaryDirectory(prefix="k18-make-path-") as temp:
            root = Path(temp)
            site = root / "site[1]"
            site.mkdir()
            (site / "index.html").write_text("expected path\n", encoding="utf-8")
            glob_match = root / "site1"
            glob_match.mkdir()
            (glob_match / "index.html").write_text("wrong path\n", encoding="utf-8")
            os.symlink(ROOT / "tools", root / "tools", target_is_directory=True)
            make_args = [
                make,
                "-C",
                str(root),
                "-f",
                str(ROOT / "Makefile"),
                f"SITE={site}",
                "B=build",
            ]

            result = subprocess.run(
                [*make_args, "build/site.conf"],
                capture_output=True,
                text=True,
                check=False,
            )

            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            site_conf = (root / "build" / "site.conf").read_text(encoding="utf-8").splitlines()
            self.assertTrue(any(line.startswith(f"{site}/index.html ") for line in site_conf[6:]))
            self.assertFalse(any(line.startswith(f"{glob_match}/index.html ") for line in site_conf[6:]))

            cert = root / "cert"
            cert.mkdir()
            (cert / "server.key").touch()
            (cert / "server.pem").touch()
            build = root / "build"
            (build / "names.conf").write_text("k18test \n", encoding="utf-8")
            (build / "gen.inc").touch()

            result = subprocess.run(
                [
                    make,
                    "-C",
                    str(root),
                    "-f",
                    str(ROOT / "Makefile"),
                    f"SITE={site}",
                    "B=build",
                    "NAME=k18test",
                    "ID=cert/server.key cert/server.pem",
                    "GEN=build/gen.inc",
                    "build/site.bin",
                ],
                capture_output=True,
                text=True,
                check=False,
            )

            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertTrue((build / "site.bin").is_file())
            packed = json.loads((build / "site.json").read_text(encoding="utf-8"))
            self.assertEqual(
                packed["paths"]["/index.html"]["sha256"],
                hashlib.sha256(b"expected path\n").hexdigest(),
            )


if __name__ == "__main__":
    unittest.main()

"""Tests for packed site response selection."""
import json
import os
import re
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import pack  # noqa: E402


class BrotliSelectionTests(unittest.TestCase):
    def pack_with_sizes(self, gzip_size, brotli_size):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            site, out = root / "site", root / "out"
            site.mkdir()
            body = b"x" * 3000
            (site / "large.txt").write_bytes(body)
            out.mkdir()
            env = {"COMPRESS": "1", "CACHE": "600", "HSTS": "", "HEADERS": ""}
            with patch.dict(os.environ, env, clear=False), \
                    patch.object(pack.gzip, "compress", return_value=b"g" * gzip_size), \
                    patch.object(pack, "brotli_encoder", return_value=lambda _: b"b" * brotli_size):
                pack.main(str(site), str(out))
            metadata = json.loads((out / "site.json").read_text())
            self.site = (out / "site.bin").read_bytes()
            self.at = int(re.search(r"AT_OFF equ (\d+)", (out / "site.inc").read_text()).group(1))
            return metadata["paths"]["/large.txt"].get("forms", {})

    def word(self, at, size=4):
        return int.from_bytes(self.site[at:at + size], "little")

    def served(self, accept, path=b"/large.txt"):
        """Head and body of what a client whose Accept-Encoding is this gets for a path:
        site.bin as the server reads it (src/request.asm: `record` finds the path, `pick`
        takes the form four responses on for brotli, or two on for gzip)."""
        mask = self.at // 8 - 1
        slot = pack.fnv(path) & mask
        while True:
            rec = self.word(slot * 8 + 4)
            self.assertTrue(rec, "the path is not in the table")
            if self.word(slot * 8) == pack.fnv(path) and self.site[rec + 4:rec + 4 + self.word(rec + 2, 2)] == path:
                break
            slot = (slot + 1) & mask
        n = self.word(rec, 2)
        flags = self.word(self.at + 16 * n + 12)
        if flags & 4 and b"br" in accept:
            n += 4
        elif flags & 6 and b"gzip" in accept:
            n += 2
        at, size, head = (self.word(self.at + 16 * n + k) for k in (0, 4, 8))
        return self.site[at:at + head], self.site[at + head:at + size]

    def test_brotli_can_qualify_when_gzip_misses_ten_percent(self):
        forms = self.pack_with_sizes(gzip_size=2820, brotli_size=2300)
        self.assertIn("br", forms)
        self.assertNotIn("gzip", forms)

    def test_brotli_alone_leaves_gzip_clients_the_file_as_it_is(self):
        self.pack_with_sizes(gzip_size=2820, brotli_size=2300)
        for accept in (b"", b"gzip", b"gzip, deflate"):
            head, body = self.served(accept)
            self.assertNotIn(b"Content-Encoding", head, accept)
            self.assertEqual(body, b"x" * 3000, accept)
        for accept in (b"br", b"gzip, deflate, br"):
            head, body = self.served(accept)
            self.assertIn(b"\r\nContent-Encoding: br\r\n", head, accept)
            self.assertEqual(body, b"b" * 2300, accept)
        self.assertEqual(self.site.count(b"x" * 3000), 1)       # (gzip's place costs no second copy)

    def test_each_client_gets_its_own_form_when_both_are_kept(self):
        forms = self.pack_with_sizes(gzip_size=2500, brotli_size=1000)
        self.assertEqual(set(forms), {"plain", "gzip", "br"})
        for accept, coding, body in ((b"", None, b"x" * 3000), (b"gzip", b"gzip", b"g" * 2500),
                                     (b"br", b"br", b"b" * 1000), (b"gzip, deflate, br", b"br", b"b" * 1000)):
            head, got = self.served(accept)
            self.assertEqual(got, body, accept)
            if coding:
                self.assertIn(b"\r\nContent-Encoding: " + coding + b"\r\n", head, accept)
            else:
                self.assertNotIn(b"Content-Encoding", head, accept)

    def test_brotli_is_omitted_without_an_additional_wire_record(self):
        forms = self.pack_with_sizes(gzip_size=2500, brotli_size=2499)
        self.assertIn("gzip", forms)
        self.assertNotIn("br", forms)


class SiteSymlinkTests(unittest.TestCase):
    def pack(self, site, out):
        env = {"COMPRESS": "0", "CACHE": "600", "HSTS": "", "HEADERS": ""}
        with patch.dict(os.environ, env, clear=False):
            pack.main(str(site), str(out))

    def test_rejects_file_symlink_before_reading_target(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            site, out = root / "site", root / "out"
            site.mkdir()
            out.mkdir()
            target = root / "secret.txt"
            target.write_text("synthetic secret", encoding="utf-8")
            (site / "public.txt").symlink_to(target)

            with self.assertRaisesRegex(SystemExit, "public.txt must not be a symlink"):
                self.pack(site, out)
            self.assertFalse((out / "site.bin").exists())


    def test_rejects_directory_symlink(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            site, outside, out = root / "site", root / "outside", root / "out"
            site.mkdir()
            outside.mkdir()
            out.mkdir()
            (outside / "secret.txt").write_text("synthetic secret", encoding="utf-8")
            (site / "linked").symlink_to(outside, target_is_directory=True)

            with self.assertRaisesRegex(SystemExit, "linked must not be a symlink"):
                self.pack(site, out)
            self.assertFalse((out / "site.bin").exists())

    def test_rejects_site_root_symlink(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            outside, out = root / "outside", root / "out"
            outside.mkdir()
            out.mkdir()
            (outside / "secret.txt").write_text("synthetic secret", encoding="utf-8")
            site = root / "site"
            site.symlink_to(outside, target_is_directory=True)

            with self.assertRaisesRegex(SystemExit, "site directory must not be a symlink"):
                self.pack(f"{site}{os.sep}", out)
            self.assertFalse((out / "site.bin").exists())

    def test_does_not_follow_parent_symlink_replaced_after_enumeration(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            site, outside, out = root / "site", root / "outside", root / "out"
            (site / "sub").mkdir(parents=True)
            outside.mkdir()
            out.mkdir()
            (site / "sub" / "public.txt").write_text("public", encoding="utf-8")
            (outside / "public.txt").write_text("synthetic secret", encoding="utf-8")
            enumerate_site = pack.site_files

            def replace_parent_after_enumeration(path):
                result = enumerate_site(path)
                (site / "sub").rename(site / "saved")
                (site / "sub").symlink_to(outside, target_is_directory=True)
                return result

            with patch.object(pack, "site_files", side_effect=replace_parent_after_enumeration):
                with self.assertRaisesRegex(SystemExit, "cannot safely open sub/public.txt"):
                    self.pack(site, out)
            self.assertFalse((out / "site.bin").exists())


class ResponseHeaderConfigTests(unittest.TestCase):
    def test_accepts_safe_site_security_headers(self):
        headers = pack.response_headers("Content-Security-Policy: default-src 'self';;Referrer-Policy: no-referrer")
        self.assertEqual(headers, [b"Content-Security-Policy: default-src 'self'", b"Referrer-Policy: no-referrer"])

    def test_rejects_malformed_header_line(self):
        with self.assertRaisesRegex(SystemExit, "invalid HEADERS entry"):
            pack.response_headers("not-a-header")

    def test_rejects_header_name_with_whitespace(self):
        with self.assertRaisesRegex(SystemExit, "invalid HEADERS entry"):
            pack.response_headers("Bad Name: value")

    def test_rejects_control_characters_in_value(self):
        with self.assertRaisesRegex(SystemExit, "invalid HEADERS entry"):
            pack.response_headers("X-Test: good\x00bad")

    def test_rejects_server_managed_framing_headers_case_insensitively(self):
        for header in ("Content-Length: 999", "transfer-encoding: chunked", "Connection: close"):
            with self.subTest(header=header), self.assertRaisesRegex(SystemExit, "managed by k18"):
                pack.response_headers(header)


if __name__ == "__main__":
    unittest.main()

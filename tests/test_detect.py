import base64
import contextlib
import http.server
import importlib.util
import io
import json
import pathlib
import runpy
import sys
import tempfile
import threading
import unittest
from unittest import mock

FILE = pathlib.Path(__file__).parent.parent / "lib" / "detect_apps.py"
spec = importlib.util.spec_from_file_location("detect_apps", FILE)
detect = importlib.util.module_from_spec(spec)
spec.loader.exec_module(detect)

ENVS = [
    {"name": "prod", "domain": "example.test", "var": "DOM"},
    {"name": "dev", "domain": "dev.example.test", "var": ""},
]


def lines(rules, envs=ENVS, www=False):
    return detect.proposal(detect.hosts_and_paths(rules, envs, www), envs)


class Detect(unittest.TestCase):
    def test_environments(self):
        self.assertEqual(
            lines(["Host(`a.example.test`)", "Host(`a.dev.example.test`)", "Host(`b.dev.example.test`)"]),
            ["a|a.{domain}|a|", "b|b.{domain}|b|envs=dev"],
        )

    def test_foreign_host_and_bare_domain(self):
        self.assertEqual(lines(["Host(`other.org`)"]), ["other-org|other.org|other.org|"])
        self.assertEqual(lines(["Host(`example.test`)"], ENVS[:1]), ["site|{domain}|site|"])

    def test_paths(self):
        rule = 'Host(`{{env "DOM"}}`) && PathPrefix(`/Shop`)'
        api = "Host(`example.test`) && (PathPrefix(`/ShopApi/`))"
        self.assertEqual(
            lines([rule, api], ENVS[:1]),
            ["shop|{domain}/Shop|Shop|group=shop", "shopapi|{domain}/ShopApi|ShopApi|group=shop;grace=yes"],
        )

    def test_whole_host_wins(self):
        rules = ["Host(`a.example.test`)", "Host(`a.example.test`) && PathPrefix(`/x`)"]
        self.assertEqual(lines(rules, ENVS[:1]), ["a|a.{domain}|a|"])

    def test_www_negation_duplicates(self):
        rules = ["Host(`www.example.test`, `x.example.test`) && !Host(`no.example.test`)", "Host(`x`)", "PathPrefix(`/`)"]
        self.assertEqual(
            lines(rules, ENVS[:1], www=True), ["site|{domain}|site|", "x|x|x|", "x-2|x.{domain}|x|"]
        )

    def test_files_and_main(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "envs").write_text("# c|\n\nprod|P|example.test|\n")
            (root / "a.yml").write_text('x:\n  rule: "Host(`a.example.test`)"\n')
            (root / "maintenance-common.yml").write_text("rule: Host(`z.example.test`)\n")
            (root / "note.txt").write_text("rule: Host(`t.example.test`)\n")
            out, err = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                args = ["--envs", str(root / "envs"), "--dir", tmp]
                self.assertEqual(detect.main(args), 0)
                (root / "a.yml").unlink()
                self.assertEqual(detect.main(args), 1)
                (root / "envs").write_text("")
                self.assertEqual(detect.main(args), 2)
                with mock.patch.object(sys, "argv", ["x", *args]), self.assertRaises(SystemExit) as stop:
                    runpy.run_path(str(FILE), run_name="__main__")
                self.assertEqual(stop.exception.code, 2)
            self.assertIn("a|a.{domain}|a|", out.getvalue())
            self.assertNotIn("z.", out.getvalue())

    def test_api(self):
        seen = []

        class Api(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                seen.append(self.headers.get("Authorization"))
                first = self.path.endswith("page=1")
                data = [{"name": "a@file", "rule": "Host(`a`)"}, {"name": "api@internal", "provider": "internal"}]
                body = json.dumps(data if first else [{"name": "maintenance-x@file"}, {"name": "b", "rule": "Host(`b`)"}])
                self.send_response(200)
                self.send_header("X-Next-Page", "2" if first else "1")
                self.end_headers()
                self.wfile.write(body.encode())

            def log_message(self, *args):
                pass

        server = http.server.HTTPServer(("127.0.0.1", 0), Api)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        url = f"http://127.0.0.1:{server.server_port}/"
        self.assertEqual(detect.rules_from_api(url, "u:p"), ["Host(`a`)", "Host(`b`)"])
        self.assertEqual(seen[0], "Basic " + base64.b64encode(b"u:p").decode())
        self.assertEqual(len(detect.rules_from_api(url, "")), 2)
        self.assertIsNone(seen[-1])
        with tempfile.NamedTemporaryFile("w", suffix="envs") as envs:
            envs.write("p|P|x.org|\n")
            envs.flush()
            with contextlib.redirect_stdout(io.StringIO()) as out:
                self.assertEqual(detect.main(["--envs", envs.name, "--url", url]), 0)
        self.assertIn("a|a|a|", out.getvalue())
        server.shutdown()
        server.server_close()


if __name__ == "__main__":
    unittest.main()

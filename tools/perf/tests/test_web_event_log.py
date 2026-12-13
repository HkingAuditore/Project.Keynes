import io
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from tools.serve_web import GodotWebRequestHandler


class WebEventLogTest(unittest.TestCase):
    def test_concurrent_frame_and_diagnostic_posts_survive(self):
        with TemporaryDirectory() as tmp:
            log = Path(tmp) / "events.jsonl"

            class Handler(GodotWebRequestHandler):
                def __init__(self, index):
                    self.event_log = log
                    self.path = "/_log"
                    payload = json.dumps({"i": index, "e": "frame", "data": "x" * (index % 11 * 1234)}).encode()
                    self.rfile = io.BytesIO(payload)
                    self.headers = {"Content-Length": str(len(payload))}
                    self.request_version = "HTTP/1.1"
                    self.command = "POST"
                    self.wfile = io.BytesIO()
                    self.do_POST()

                def log_request(self, *args):
                    pass

            with ThreadPoolExecutor(max_workers=16) as pool:
                list(pool.map(Handler, range(300)))
            records = [json.loads(line) for line in log.read_text(encoding="utf8").splitlines()]
            self.assertEqual(sorted(r["i"] for r in records), list(range(300)))
            for row in records:
                self.assertEqual(row["data"], "x" * (row["i"] % 11 * 1234))

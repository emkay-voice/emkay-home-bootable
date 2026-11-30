"""The "getting ready" page on port 80 while Emkay Home is set up.

Every address gives the page (index.html); /status gives how far the first
boot is (/run/emkay-home-setup.json, written by emkay-home-firstboot), and
/icon.svg the house. Nothing else, and nothing from the outside world.
"""
import http.server
import json
from pathlib import Path

HERE = Path(__file__).parent
STATUS = Path("/run/emkay-home-setup.json")


class Page(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/status":
            try:
                body, kind = STATUS.read_bytes(), "application/json"
            except OSError:
                body, kind = json.dumps({"step": "network", "failed": False}).encode(), "application/json"
        elif path == "/icon.svg":
            body, kind = (HERE / "icon.svg").read_bytes(), "image/svg+xml"
        else:
            body, kind = (HERE / "index.html").read_bytes(), "text/html; charset=utf-8"
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


http.server.ThreadingHTTPServer(("", 80), Page).serve_forever()

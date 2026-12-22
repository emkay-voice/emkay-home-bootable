"""The "getting ready" page on port 80, until the house itself has it.

Every address gives the page (index.html) – so a phone on the setup Wi-Fi shows it
by itself as the sign-in page – but /api/…, the house's own, which isn't there yet.
/status is how far the machine is, or what it asks (/run/emkay-home-setup.json,
written by emkay-home-where, -wifi and -start); /icon.svg the house, /texts.js the
page's languages. What it asks is answered with a POST, only while it is asked:

    /choose   {"disk": "sda"}, or "" for the stick: where the house should live
    /confirm  {"code": "1234"}: the digits on the PC's screen, or "" to go back
    /wifi     {"ssid", "password"}
"""
import http.server
import json
from pathlib import Path

HERE = Path(__file__).parent
STATUS = Path("/run/emkay-home-setup.json")
CHOICE = Path("/run/emkay-home-choice")      # where the house should live: a disk's name, or "" for the stick
CODE = Path("/run/emkay-home-code")          # the digits typed on the page, or "" to go back
WIFI = Path("/run/emkay-home-wifi")          # the Wi-Fi a Pi should join: {"ssid", "password"}


class Page(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?")[0]
        if path.startswith("/api/"):
            # the house's own addresses: not here yet (the page and the test ask them)
            self.send_error(404)
            return
        if path == "/status":
            try:
                body, kind = STATUS.read_bytes(), "application/json"
            except OSError:
                body, kind = json.dumps({"step": "starting", "failed": False}).encode(), "application/json"
        elif path == "/texts.js":
            body, kind = (HERE / "texts.js").read_bytes(), "text/javascript; charset=utf-8"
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

    def do_POST(self):
        """What the machine asks, only while it asks it."""
        path = self.path.split("?")[0]
        try:
            step = json.loads(STATUS.read_text()).get("step")
            body = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
        except (OSError, ValueError):
            step, body = None, {}
        if path == "/choose" and step == "choose":
            disk = str(body.get("disk") or "")
            if all(c.isalnum() for c in disk):
                CHOICE.write_text(disk)
                return self.done()
        elif path == "/confirm" and step == "confirm":
            code = str(body.get("code") or "")
            if code == "" or (len(code) == 4 and code.isdecimal()):
                CODE.write_text(code)
                return self.done()
        elif path == "/wifi" and step == "wifi":
            ssid, password = str(body.get("ssid") or ""), str(body.get("password") or "")
            if 0 < len(ssid.encode()) <= 32 and len(password) <= 63:
                WIFI.touch(mode=0o600)
                WIFI.write_text(json.dumps({"ssid": ssid, "password": password}))
                return self.done()
        self.send_error(409)

    def done(self):
        self.send_response(204)
        self.end_headers()

    def log_message(self, *args):
        pass


http.server.ThreadingHTTPServer(("", 80), Page).serve_forever()

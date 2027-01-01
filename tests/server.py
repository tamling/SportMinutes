# A small stand-in for the workout history of SparkyFitness, used by tests/run.sh.
import datetime, json, ssl, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

START = datetime.date(2027, 1, 1)
ENTRIES = [{"id": str(i), "type": "individual", "name": "Cycling", "duration_minutes": 20, "entry_time": "08:00:00", "notes": None,
            "entry_date": str(START - datetime.timedelta(days=i)), "source": "Strava"} for i in range(250)]


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        query = {k: int(v[0]) for k, v in parse_qs(url.query).items()}
        status, body = 200, {}
        if url.path.startswith("/moved"):
            status = 302
        elif self.headers.get("X-API-Key") != "right":
            status = 401
        else:
            size = query["pageSize"]
            first = (query["page"] - 1) * size
            body = {"sessions": ENTRIES[first:first + size],
                    "pagination": {"page": query["page"], "pageSize": size, "totalCount": len(ENTRIES), "hasMore": first + size < len(ENTRIES)}}
        self.send_response(status)
        if status == 302:
            self.send_header("Location", "/api/v2/exercise-entries/history?" + url.query)
        self.end_headers()
        self.wfile.write(json.dumps(body).encode())

    def log_message(self, *args):
        pass


# With a certificate and key as arguments it speaks HTTPS on another port.
server = ThreadingHTTPServer(("127.0.0.1", 8798 if len(sys.argv) > 2 else 8799), Handler)
if len(sys.argv) > 2:
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(sys.argv[1], sys.argv[2])
    server.socket = context.wrap_socket(server.socket, server_side=True, do_handshake_on_connect=False)
server.serve_forever()

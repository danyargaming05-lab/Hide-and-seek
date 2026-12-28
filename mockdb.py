# Tiny stand-in for Firebase Realtime Database, used by the build test.
import json, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
db = {}
def stamp(v):
    if isinstance(v, dict):
        return int(time.time() * 1000) if ".sv" in v else {k: stamp(x) for k, x in v.items()}
    return v
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def handle_one(self):
        parts = self.path.split("?")[0][1:-5].split("/")
        n = int(self.headers.get("Content-Length") or 0)
        body = stamp(json.loads(self.rfile.read(n))) if n else None
        node = db
        for p in parts[:-1]:
            node = node.setdefault(p, {})
        key = parts[-1]
        if self.command == "PUT":
            node[key] = body
        elif self.command == "PATCH":
            node.setdefault(key, {}).update(body)
        elif self.command == "DELETE":
            node.pop(key, None)
        out = json.dumps(body if self.command in ("PUT", "PATCH") else node.get(key)).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)
    do_GET = do_PUT = do_PATCH = do_DELETE = handle_one
ThreadingHTTPServer(("127.0.0.1", 8765), H).serve_forever()

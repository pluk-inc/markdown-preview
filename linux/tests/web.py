import contextlib
import http.server
import os
import sys

PIECE = b"x" * 65536
MOST = 200_000_000


class Handler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        port = self.server.server_port
        name = self.path.split("?")[0]
        if name == "/again.png":
            self.answer(302, {"Location": "/red.png?again", "Content-Length": "0"})
        elif name == "/away.png":
            self.answer(302, {"Location": f"http://localhost:{port}/leak.png", "Content-Length": "0"})
        elif name == "/large.png":
            self.answer(200, {"Content-Length": str(MOST)}, True)
        elif name == "/endless.png":
            self.answer(200, {}, True)
        elif name == "/refused.png":
            self.answer(401, {"WWW-Authenticate": 'Basic realm="x"'}, True)
        elif name == "/moved.png":
            self.answer(421, {}, True)
        else:
            super().do_GET()

    def answer(self, status, headers, body=False):
        self.send_response(status)
        for name, value in headers.items():
            self.send_header(name, value)
        self.end_headers()
        sent = 0
        with contextlib.suppress(OSError):
            while body and sent < MOST:
                self.wfile.write(PIECE)
                sent += len(PIECE)
        if body:
            sys.stdout.write(f"sent {self.path} {sent}\n")
        self.close_connection = True


os.chdir(sys.argv[2])
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()

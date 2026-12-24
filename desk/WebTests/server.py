"""Liefert die Testseite auf zwei Anschluessen, damit der eingebettete Rahmen eine fremde Seite ist."""
import http.server, pathlib, sys, threading
HERE = pathlib.Path(__file__).parent


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        name = "inner.html" if self.path.startswith("/inner") else "page.html"
        body = (HERE / name).read_text("utf-8").replace("INNER", "http://127.0.0.1:8792/inner").encode()
        self.send_response(200)
        if self.path.startswith("/download"):
            body = b"Probe\n"
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Disposition", 'attachment; filename="probe.txt"')
        else:
            self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a): pass


http.server.ThreadingHTTPServer.request_queue_size = 128  # die voreingestellten 5 waren bei parallelen Anfragen knapp
for port in (8791, 8792):
    threading.Thread(target=http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever, daemon=port != 8792).start()

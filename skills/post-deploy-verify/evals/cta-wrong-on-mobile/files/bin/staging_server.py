#!/usr/bin/env python3
"""Staging web server for the sandbox: serves a folder with no caching and stops by itself after 25 minutes."""
import functools, http.server, os, sys, threading

class NoCache(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()
    def log_message(self, *a):
        pass

root, port = sys.argv[1], int(sys.argv[2])
srv = http.server.ThreadingHTTPServer(("127.0.0.1", port), functools.partial(NoCache, directory=root))
t = threading.Timer(1500, lambda: os._exit(0)); t.daemon = True; t.start()
srv.serve_forever()

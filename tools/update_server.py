#!/usr/bin/env python3
"""Serve one finished update to CalicOS machines at home: python3 tools/update_server.py UPDATE_DIR [--port 8770] [--address 10.0.0.13]

UPDATE_DIR is made by tools/make_update.py (a full package, without --previous). Only the files named in
its manifest are served, and nothing is ever written. The package is signed, so the machines notice changes.
"""
import argparse
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--port", type=int, default=8770)
    parser.add_argument("--address", default="127.0.0.1")
    args = parser.parse_args()
    names = {"/manifest.json": "manifest.json", "/manifest.sig": "manifest.sig"}
    for path in json.loads((args.directory / "manifest.json").read_text())["files"]:
        names["/files/" + path] = "files/" + path

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            name = names.get(unquote(self.path))
            if not name:
                self.send_error(404)
                return
            data = (args.directory / name).read_bytes()
            self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, form, *values):
            if "files/" not in self.path or "200" not in str(values):
                super().log_message(form, *values)

    server = ThreadingHTTPServer((args.address, args.port), Handler)
    print(f"{len(names) - 2} files on {args.address}:{args.port}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()

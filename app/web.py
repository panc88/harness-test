"""A one-page toy app: lists fake expenses and their average.

Usage: python -m app.web /tmp/demo.db 8000
"""

import html
import sqlite3
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

from app.stats import average, median, smallest


def render(db_path):
    con = sqlite3.connect(db_path)
    rows = con.execute(
        "SELECT day, description, amount FROM expenses ORDER BY day"
    ).fetchall()
    con.close()
    items = "".join(
        f"<tr><td>{html.escape(d)}</td><td>{html.escape(t)}</td>"
        f"<td style='text-align:right'>{a:.2f}</td></tr>"
        for d, t, a in rows
    )
    avg = average([a for _, _, a in rows])
    return (
        "<!doctype html><html><head><meta charset='utf-8'><title>Expenses</title>"
        "<style>body{font-family:sans-serif;margin:2rem}td{padding:2px 12px}</style>"
        "</head><body><h1>Expenses (fake data)</h1>"
        f"<p id='average'>Average: {avg:.2f}</p>"
        f"<p id='median'>Median: {median([a for _, _, a in rows]):.2f}</p>"
        f"<p id='smallest'>Smallest: {smallest([a for _, _, a in rows]):.2f}</p>"
        f"<table>{items}</table></body></html>"
    )


def serve(db_path, port):
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            body = render(db_path).encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.end_headers()
            self.wfile.write(body)

    HTTPServer(("127.0.0.1", port), Handler).serve_forever()


if __name__ == "__main__":
    serve(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 8000)

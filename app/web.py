from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from os import environ

import psycopg

from db import connect, password


class ShopHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == '/healthz':
            self.respond(200, 'ok')
            return
        if self.path != '/':
            self.respond(404, 'unknown route')
            return

        zone = environ['ZONE']
        try:
            with connect(password()) as conn:
                count, recovering = conn.execute(
                    'SELECT count(*), pg_is_in_recovery() FROM notes'
                ).fetchone()
            status = 'READONLY' if recovering else 'ok'
            self.respond(200, f'zone={zone} db={status} notes={count}')
        except (OSError, psycopg.Error):
            self.respond(200, f'zone={zone} db=DOWN notes=?')

    def respond(self, status, content):
        body = (content + '\n').encode()
        self.send_response(status)
        self.send_header('Content-Type', 'text/plain; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


ThreadingHTTPServer(('0.0.0.0', 8000), ShopHandler).serve_forever()

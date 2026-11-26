
import socketserver
import threading
import time

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HOST = "10.10.10.2"


class HTTPHandler(BaseHTTPRequestHandler):

    def do_GET(self):
        message = b"Firewall test successful\n"

        self.send_response(200)
        self.send_header("Content-Length", str(len(message)))
        self.end_headers()
        self.wfile.write(message)


class UDPHandler(socketserver.BaseRequestHandler):

    def handle(self):
        data, sock = self.request
        sock.sendto(data, self.client_address)


servers = []

for port in [8080, 8081]:

    server = ThreadingHTTPServer(
        (HOST, port), HTTPHandler
    )

    servers.append(server)


for port in [9000, 9001]:

    server = socketserver.ThreadingUDPServer(
        (HOST, port), UDPHandler
    )

    servers.append(server)


for server in servers:

    thread = threading.Thread(
        target=server.serve_forever,
        daemon=True
    )

    thread.start()

    print(f"Listening on {server.server_address}", flush=True)


while True:
    time.sleep(1)

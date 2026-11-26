
import socket
import sys

HOST = "10.10.10.2"
PORT = int(sys.argv[1])

message = b"firewall-test"

try:

    with socket.socket(
        socket.AF_INET,
        socket.SOCK_DGRAM
    ) as sock:

        sock.settimeout(2)

        sock.sendto(message, (HOST, PORT))

        data, address = sock.recvfrom(1024)

        if data != message or address != (HOST, PORT):
            sys.exit(2)

        print("UDP response received")
        sys.exit(0)

except socket.timeout:

    print("UDP timeout")
    sys.exit(28)

except OSError as error:

    print(error)
    sys.exit(2)

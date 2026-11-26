import ipaddress
import sys

count = int(sys.argv[1])

network = ipaddress.ip_network("198.18.0.0/15")

for index, address in enumerate(network.hosts()):

    if index >= count:
        break

    print(address)

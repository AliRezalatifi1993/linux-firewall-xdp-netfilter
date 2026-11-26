
CLANG := clang
ARCH_INCLUDE := /usr/include/$(shell gcc -dumpmachine)

BPF_FLAGS := -O2 -g -target bpf -I$(ARCH_INCLUDE)

.PHONY: all setup build services iptables nftables xdp \
        xdp-native baseline test benchmark plot status clean

all: build

setup:
	bash lab/setup.sh

build: xdp/firewall.bpf.o

xdp/firewall.bpf.o: xdp/firewall.bpf.c
	$(CLANG) $(BPF_FLAGS) -c $< -o $@

services:
	sudo ip netns exec fw-server python3 tests/services.py

iptables:
	bash lab/firewall.sh iptables

nftables:
	bash lab/firewall.sh nftables

xdp: build
	bash lab/firewall.sh xdp

xdp-native: build
	bash lab/firewall.sh xdp-native

baseline:
	bash lab/firewall.sh none

test: build
	bash tests/test_firewall.sh

benchmark: build
	bash benchmarks/benchmark.sh

plot:
	python3 benchmarks/plot_results.py

status:
	sudo ip -n fw-server -details link show veth-s
	sudo bpftool prog show
	sudo ip netns exec fw-server nft list ruleset

clean:
	bash lab/cleanup.sh
	rm -f xdp/*.o

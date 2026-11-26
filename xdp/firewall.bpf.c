
#include <linux/bpf.h>
#include <linux/if_ether.h>
#include <linux/ip.h>
#include <linux/in.h>
#include <linux/tcp.h>
#include <linux/udp.h>

#include <bpf/bpf_helpers.h>
#include <bpf/bpf_endian.h>

SEC("xdp")
int xdp_firewall(struct xdp_md *ctx)
{
    void *data = (void *)(long)ctx->data;
    void *data_end = (void *)(long)ctx->data_end;

    /* 1. Parse Ethernet */
    struct ethhdr *eth = data;

    if ((void *)(eth + 1) > data_end)
        return XDP_PASS;

    /* 2. Process only IPv4 */
    if (eth->h_proto != bpf_htons(ETH_P_IP))
        return XDP_PASS;

    /* 3. Parse IPv4 */
    struct iphdr *ip = (void *)(eth + 1);

    if ((void *)(ip + 1) > data_end)
        return XDP_PASS;

    if (ip->version != 4 || ip->ihl < 5)
        return XDP_PASS;

    /* Skip fragmented IPv4 traffic in version 1 */
    if (ip->frag_off & bpf_htons(0x3fff))
        return XDP_PASS;

    /* Account for variable IPv4 header length */
    __u32 ip_header_length = ip->ihl * 4;

    void *transport_header =
        (void *)ip + ip_header_length;

    if (transport_header > data_end)
        return XDP_PASS;

    /* 4. Parse TCP */
    if (ip->protocol == IPPROTO_TCP) {

        struct tcphdr *tcp = transport_header;

        if ((void *)(tcp + 1) > data_end)
            return XDP_PASS;

        if (tcp->dest == bpf_htons(8081))
            return XDP_DROP;
    }

    /* 5. Parse UDP */
    if (ip->protocol == IPPROTO_UDP) {

        struct udphdr *udp = transport_header;

        if ((void *)(udp + 1) > data_end)
            return XDP_PASS;

        if (udp->dest == bpf_htons(9000))
            return XDP_DROP;
    }

    /* 6. Allow other traffic */
    return XDP_PASS;
}

char LICENSE[] SEC("license") = "GPL";

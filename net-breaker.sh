#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_NAME="${0##*/}"

GREEN='\033[32m'
YELLOW='\033[33m'
RED='\033[31m'
CYAN='\033[36m'
MAGENTA='\033[35m'
WHITE='\033[37m'
RESET='\033[0m'

actions=(SCAN TRACE CONNECT AUTH SYNC ROUTE PROBE HANDSHAKE ENUM RESOLVE RELAY PIVOT DECRYPT INJECT FORWARD TUNNEL REBUILD INDEX PARSE REKEY BIND ECHO BRIDGE CAPTURE FINGERPRINT CLONE REPLAY MONITOR EXFIL RECON EGRESS INGRESS MIGRATE OBFUSCATE SCRAMBLE PURGE)
ipv4_hosts=(10.0.0.1 192.168.1.1 172.16.0.1 127.0.0.1 8.8.8.8 1.1.1.1 10.13.37.42 192.168.43.1 172.20.10.1 10.42.0.7 172.31.255.9 192.168.0.42 198.51.100.10 203.0.113.5 54.239.28.85 74.125.131.139 100.64.0.11 192.0.2.15 10.77.88.99 13.37.13.37 172.29.18.44 192.168.100.250 10.10.10.10 172.18.0.3 8.8.4.4 1.0.0.1 10.0.0.99 192.168.44.7 172.16.8.12 10.255.255.1 203.0.113.77 198.18.0.1 192.168.222.8 10.1.2.3 172.22.0.5 100.120.250.7 192.168.50.2 10.20.30.40 192.168.1.254 172.32.0.1 10.99.99.99 198.51.100.88 203.0.113.99 192.0.2.44 10.14.0.37 172.21.44.8 74.6.231.20 8.26.0.1 192.168.88.1 10.8.8.8 172.17.0.2)
ipv6_hosts=(2001:db8::1 2001:4860:4860::8888 2606:4700:4700::1111 fd00:10:20::1 2001:db8:beef::42 fc00::1 2001:db8:1234::9 2001:db8:85a3::8a2e:370:7334 2606:4700:4700::64 2001:4860:4860::64 2001:db8:abcd:ef01::10 2001:db8:0:1::42 2001:db8:dead:beef::1 2001:10:20:30::5 2607:f8b0:4004:80a::200e 2a00:1450:4009:823::200e 2a03:2880:f12f:83:face:b00c::25de 2400:cb00:2048:1::c629:d7a2 2600:1f18:1f5a:7d00::1 2404:6800:4003:c00::1f 2a00:1450:400e:809::2003 2001:4860:4860:0:0:0:0:8888 2001:4860:4860:0:0:0:0:8844 2401:fa00:4:1::2 2400:cb00:2048:1::c629:d7a3 2606:4700:3030::ac43:7c0f 2620:fe::9 2620:fe::fe 2001:67c:2b8::1 2001:67c:2b8:0:0:0:0:1 2001:db8:99::1 2001:db8:8888::8 2001:db8:1::1 2001:db8:cafe::1 2001:db8:f00d::1 2001:db8:face::feed 2001:db8:babe::1 2001:db8:1f00::1 2001:db8:1:2:3:4:5:6 2001:db8:0:0:0:0:0:1 2001:db8:ffff:ffff::1 2001:db8:aaaa:bbbb::1 2001:db8:cccc:dddd::1 2001:db8:1234:5678::1 2001:db8:abcd::1234 2001:db8:feed:beef::2 2001:db8:0:0:1::1 2001:db8:0:0:2::1 2606:4700:4700:0000:0000:0000:0000:0001 2a06:98c1:3120::1 2a00:1450:4007:80a::2004 2606:4700:3033::ac43:1d5d 2606:4700:3035::6815:1)
hosts=("${ipv4_hosts[@]}" "${ipv6_hosts[@]}")
statuses=(OK ACCEPTED ESTABLISHED COMPLETE RETRY TIMEOUT REFUSED FILTERED PENDING BYPASS LOCKED INVALID VERIFIED)

mode="mixed"
mode_names=(mixed network kernel crypto stealth tunnel)
mode_index=0

rate=5
limit=0
color_enabled=true
show_progress=false

usage() {
    cat <<EOF
Usage: ${SCRIPT_NAME} [options]

Fake system log generator for dramatic terminal vibes.

Options:
  -r, --rate N            output rate in lines per second (default: 5)
  -c, --count N           print N lines and exit
  -t, --timeout N         stop after N seconds
  -m, --mode MODE         log mode: mixed, network, kernel, crypto, stealth, tunnel
  -n, --no-color          disable ANSI colors
  --show-progress         display progress bar at bottom of terminal
  -h, --help              show this help

Examples:
  ${SCRIPT_NAME}
  ${SCRIPT_NAME} --rate 10 --count 20
  ${SCRIPT_NAME} --rate 20 --timeout 5 --show-progress
  ${SCRIPT_NAME} --mode tunnel --count 25 --show-progress
EOF
}

random_hex() {
    printf '%08x%08x' "$RANDOM" "$RANDOM"
}

random_word() {
    shuf -n1 -e NODE CORE EDGE GATEWAY RELAY SOCKET BUFFER CACHE DAEMON KERNEL PROXY SESSION CHANNEL
}

random_from() {
    local -n options_ref=$1
    printf '%s' "${options_ref[$((RANDOM % ${#options_ref[@]}))]}"
}

rand_range() {
    local min=$1
    local max=$2
    printf '%d' "$((min + RANDOM % (max - min + 1)))"
}

print_colored() {
    local color="$1"
    local format="$2"
    shift 2

    if [[ "$color_enabled" == true ]]; then
        printf '%b' "$color"
        printf "$format" "$@"
        printf '%b' "$RESET"
    else
        printf "$format" "$@"
    fi
}

show_progress_bar() {
    local current=$1
    local total=$2
    local mode_label=$3
    
    if [[ $total -eq 0 ]]; then
        return
    fi
    
    local percent=$((current * 100 / total))
    local bar_width=40
    local filled=$((percent * bar_width / 100))
    
    # Build progress bar string
    local progress_bar="["
    for ((i = 0; i < bar_width; i++)); do
        if [[ $i -lt $filled ]]; then
            progress_bar+="="
        else
            progress_bar+="."
        fi
    done
    progress_bar+="]"
    
    # Output to stderr to avoid mixing with normal logs
    printf '\r[%-12s] %s %3d%%' "$mode_label" "$progress_bar" "$percent" >&2
}

cleanup() {
    printf '\n[%s] SESSION TERMINATED\n' "$(date +%T)"
    exit 0
}

trap cleanup INT TERM

while [[ $# -gt 0 ]]; do
    case "$1" in
        -r|--rate)
            [[ $# -ge 2 ]] || { echo "Missing value for $1" >&2; exit 1; }
            rate="$2"
            shift 2
            ;;
        -c|--count)
            [[ $# -ge 2 ]] || { echo "Missing value for $1" >&2; exit 1; }
            limit="$2"
            shift 2
            ;;
        -t|--timeout)
            [[ $# -ge 2 ]] || { echo "Missing value for $1" >&2; exit 1; }
            timeout_seconds="$2"
            shift 2
            ;;
        -m|--mode)
            [[ $# -ge 2 ]] || { echo "Missing value for $1" >&2; exit 1; }
            mode="$2"
            shift 2
            ;;
        -n|--no-color)
            color_enabled=false
            shift
            ;;
        --show-progress)
            show_progress=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

if [[ "$mode" != "mixed" && "$mode" != "network" && "$mode" != "kernel" && "$mode" != "crypto" && "$mode" != "stealth" && "$mode" != "tunnel" ]]; then
    echo "Mode must be one of: mixed, network, kernel, crypto, stealth, tunnel." >&2
    exit 1
fi

if ! [[ "$rate" =~ ^[1-9][0-9]*$ ]]; then
    echo "Rate must be a positive integer." >&2
    exit 1
fi

if [[ -n "${limit:-}" ]] && ! [[ "$limit" =~ ^[0-9]+$ ]]; then
    echo "Count must be a non-negative integer." >&2
    exit 1
fi

if [[ -n "${timeout_seconds:-}" ]] && ! [[ "$timeout_seconds" =~ ^[0-9]+$ ]]; then
    echo "Timeout must be a non-negative integer." >&2
    exit 1
fi

interval=$(LC_ALL=C awk -v r="$rate" 'BEGIN { printf "%.3f", 1 / r }')
end_epoch=0
if [[ -n "${timeout_seconds:-}" ]]; then
    end_epoch=$(( $(date +%s) + timeout_seconds ))
fi

line_count=0
initial_limit=$limit

while true; do
    t=$(date +%T)
    a=$(random_from actions)
    h=$(random_from hosts)
    s=$(random_from statuses)
    p=$(rand_range 20 9000)
    x=$(random_hex)
    target=$(random_from hosts)
    action=$(shuf -n1 -e LOW MEDIUM HIGH CRITICAL)
    syscall_name=$(shuf -n1 -e read write poll select connect accept ioctl mmap fork execve clone epoll_wait)
    word_a=$(random_word)
    word_b=$(random_word)
    word_c=$(random_word)

    if [[ "$mode" == "mixed" ]]; then
        mode_name="${mode_names[$mode_index]}"
        mode_index=$(( (mode_index + 1) % ${#mode_names[@]} ))
    else
        mode_name="$mode"
    fi

    case "$mode_name" in
        network)
            case $((RANDOM % 18)) in
                0) print_colored "${GREEN}" "[%s] %-10s target=%-15s port=%-5s status=[%s] ref=0x%s\n" "$t" "$a" "$h" "$p" "$s" "$x" ;;
                1) print_colored "${CYAN}" "[%s] TRACE %s -> %s -> %s -> %s hops=%d latency=%dms\n" "$t" "$h" "$(random_from hosts)" "$(random_from hosts)" "$(random_from hosts)" "$(rand_range 1 12)" "$(rand_range 1 400)" ;;
                2) print_colored "${YELLOW}" "[%s] SCAN subnet=192.168.%d.0/24 node=%d port=%d/%d/%d/%d result=%s\n" "$t" "$(rand_range 0 255)" "$(rand_range 0 255)" "$(rand_range 20 9000)" "$(rand_range 20 9000)" "$(rand_range 20 9000)" "$(rand_range 20 9000)" "$s" ;;
                3) print_colored "${MAGENTA}" "[%s] PACKET src=%s dst=%s:%d seq=0x%s ack=0x%s len=%d ttl=%d\n" "$t" "$h" "$target" "$p" "$x" "$(random_hex)" "$(rand_range 40 1500)" "$(rand_range 20 100)" ;;
                4) print_colored "${RED}" "[%s] WARNING anomaly=%s entropy=%d.%d%% node=%s severity=%s\n" "$t" "$x" "$(rand_range 0 99)" "$(rand_range 0 99)" "$h" "$action" ;;
                5) printf "[%s] AUTH token=%s session=%s attempts=%d result=%s\n" "$t" "$x" "$(random_hex)" "$(rand_range 1 9)" "$s" ;;
                6) printf "[%s] ROUTE dst=%s via=%s metric=%d hops=%d mtu=%d iface=%s\n" "$t" "$h" "$target" "$(rand_range 0 100)" "$(rand_range 1 12)" "$(rand_range 1200 1700)" "$(shuf -n1 -e eth0 wlan0 tun0 lo rmnet0)" ;;
                7) print_colored "${CYAN}" "[%s] DNS query=%s.%s.%s response=%s ttl=%d resolver=%s\n" "$t" "$(printf '%x' "$RANDOM")" "$(printf '%x' "$RANDOM")" "$(printf '%x' "$RANDOM")" "$h" "$(rand_range 10 900)" "$target" ;;
                8) print_colored "${MAGENTA}" "[%s] STREAM channel=%d rate=%d.%dMB/s buffer=%d%% jitter=%dms loss=0.%d%%\n" "$t" "$(rand_range 0 32)" "$(rand_range 0 900)" "$(rand_range 0 99)" "$(rand_range 0 100)" "$(rand_range 0 100)" "$(rand_range 0 99)" ;;
                9) print_colored "${WHITE}" "[%s] SOCKET fd=%d local=%s:%d remote=%s:%d state=%s\n" "$t" "$(rand_range 0 999)" "$h" "$p" "$target" "$(rand_range 20 9000)" "$(shuf -n1 -e LISTEN SYN_SENT ESTABLISHED FIN_WAIT CLOSE_WAIT)" ;;
                10) print_colored "${CYAN}" "[%s] FLOW src=%s dst=%s proto=%s bytes=%d packets=%d path=%s\n" "$t" "$h" "$target" "$(shuf -n1 -e TCP UDP ICMP ESP IPv6)" "$(rand_range 512 5000000)" "$(rand_range 10 9999)" "$(shuf -n1 -e nordic-east us-east-1 transit-gw edge-core)" ;;
                11) print_colored "${MAGENTA}" "[%s] REPLAY src=%s dst=%s seq=%d delta=%dms\n" "$t" "$h" "$target" "$(rand_range 1 99999)" "$(rand_range 1 500)" ;;
                12) print_colored "${GREEN}" "[%s] LB pool=%s node=%s weight=%d status=%s latency=%dms\n" "$t" "$(shuf -n1 -e pool-a pool-b pool-c)" "$h" "$(rand_range 1 100)" "$s" "$(rand_range 1 50)" ;;
                13) print_colored "${CYAN}" "[%s] BGP announce dest=%s path=%s origin=%s metric=%d\n" "$t" "$target" "64512 64513 64514" "$(shuf -n1 -e IGP EGP INCOMPLETE)" "$(rand_range 10 1000)" ;;
                14) print_colored "${YELLOW}" "[%s] VLAN id=%d src=%s dst=%s priority=%d\n" "$t" "$(rand_range 1 4094)" "$h" "$target" "$(rand_range 0 7)" ;;
                15) print_colored "${MAGENTA}" "[%s] NAT session=%s internal=%s external=%s state=%s\n" "$t" "$(random_hex)" "$h" "$target" "$(shuf -n1 -e CREATE ESTABLISHED DESTROY)" ;;
                16) print_colored "${RED}" "[%s] QoS limit=%dMB/s queue=%d drop=%d%% congestion=%s\n" "$t" "$(rand_range 100 10000)" "$(rand_range 0 8)" "$(rand_range 0 100)" "$(shuf -n1 -e NO YES SEVERE)" ;;
                17) print_colored "${WHITE}" "[%s] ARP sender=%s target=%s op=%s latency=%dms\n" "$t" "$h" "$target" "$(shuf -n1 -e REQUEST REPLY PROBE)" "$(rand_range 0 5)" ;;
            esac
            ;;
        kernel)
            case $((RANDOM % 18)) in
                0) printf "[%s] MEMORY addr=0x%s offset=0x%x block=%dKB page=%d dirty=%s\n" "$t" "$x" "$((RANDOM * 16))" "$(rand_range 1 1024)" "$(rand_range 1 99999)" "$(shuf -n1 -e YES NO)" ;;
                1) printf "[%s] THREAD id=%d cpu=%d%% mem=%dMB state=%s priority=%d\n" "$t" "$(rand_range 1 99999)" "$(rand_range 0 100)" "$(rand_range 128 4096)" "$(shuf -n1 -e RUN WAIT SLEEP BLOCK SYNC ZOMBIE)" "$(rand_range 0 40)" ;;
                2) printf "[%s] SYSTEM pid=%d syscall=%s ret=%d errno=%d ref=%s\n" "$t" "$(rand_range 100 30000)" "$syscall_name" "$(rand_range 0 3)" "$(rand_range 0 40)" "$x" ;;
                3) printf "[%s] PROCESS pid=%d name=%s cpu=%d%% mem=%dMB threads=%d state=%s\n" "$t" "$(rand_range 100 50000)" "$word_a" "$(rand_range 0 100)" "$(rand_range 32 2048)" "$(rand_range 1 64)" "$(shuf -n1 -e RUN SLEEP WAIT BLOCK)" ;;
                4) printf "[%s] SIGNAL pid=%d sig=%d action=%s result=%s\n" "$t" "$(rand_range 100 50000)" "$(rand_range 1 64)" "$(shuf -n1 -e SEND DROP IGNORE HANDLE FORWARD)" "$s" ;;
                5) printf "[%s] FILE inode=%d offset=0x%x size=%dKB mode=0%o hash=%s\n" "$t" "$(rand_range 1 999999)" "$((RANDOM * 16))" "$(rand_range 1 9000)" "$(rand_range 1 777)" "$x" ;;
                6) print_colored "${YELLOW}" "[%s] LOAD core=%d load=%d.%d%% temp=%dC freq=%dMHz governor=%s\n" "$t" "$(rand_range 0 8)" "$(rand_range 0 99)" "$(rand_range 0 99)" "$(rand_range 30 90)" "$(rand_range 300 2300)" "$(shuf -n1 -e performance powersave schedutil)" ;;
                7) print_colored "${YELLOW}" "[%s] CACHE hit=%d%% miss=%d%% entries=%d evicted=%d dirty=%s\n" "$t" "$(rand_range 0 100)" "$(rand_range 0 40)" "$(rand_range 1000 90000)" "$(rand_range 0 5000)" "$(shuf -n1 -e YES NO)" ;;
                8) print_colored "${CYAN}" "[%s] BUFFER id=%s size=%dKB used=%d%% offset=0x%x checksum=%s\n" "$t" "$(random_hex)" "$(rand_range 64 2048)" "$(rand_range 0 100)" "$((RANDOM * 32))" "$(random_hex)" ;;
                9) printf "[%s] FRAME id=0x%s type=%s size=%d flags=0x%x crc=%s\n" "$t" "$x" "$(shuf -n1 -e DATA ACK SYN FIN RST PUSH KEEPALIVE)" "$(rand_range 64 4096)" "$(rand_range 0 255)" "$(random_hex)" ;;
                10) print_colored "${GREEN}" "[%s] INDEX shard=%d key=0x%s records=%d segments=%d state=%s\n" "$t" "$(rand_range 0 128)" "$x" "$(rand_range 1000 900000)" "$(rand_range 1 99)" "$s" ;;
                11) print_colored "${MAGENTA}" "[%s] REKEY session=%s nonce=%s state=%s\n" "$t" "$(random_hex)" "$(random_hex)" "$(shuf -n1 -e INIT READY VALIDATING EXPIRED)" ;;
                12) print_colored "${RED}" "[%s] INTERRUPT cpu=%d vector=0x%x handler=%s latency=%dns\n" "$t" "$(rand_range 0 8)" "$(rand_range 0 255)" "$word_a" "$(rand_range 100 5000)" ;;
                13) print_colored "${YELLOW}" "[%s] PAGE_FAULT addr=0x%s fault_type=%s handler=%s resolved=%s\n" "$t" "$(random_hex)" "$(shuf -n1 -e PRESENT WRITE EXECUTE)" "$word_a" "$(shuf -n1 -e YES NO)" ;;
                14) print_colored "${CYAN}" "[%s] SWAP device=%s amount=%dMB used=%d%% io_latency=%dms\n" "$t" "$(shuf -n1 -e swap-0 swap-1)" "$(rand_range 100 2000)" "$(rand_range 0 100)" "$(rand_range 1 100)" ;;
                15) printf "[%s] IPC type=%s sender=%d receiver=%d msg_size=%d status=%s\n" "$t" "$(shuf -n1 -e msgqueue pipe socket)" "$(rand_range 100 30000)" "$(rand_range 100 30000)" "$(rand_range 16 4096)" "$s" ;;
                16) print_colored "${MAGENTA}" "[%s] SEMAPHORE id=%d value=%d waiters=%d operation=%s\n" "$t" "$(rand_range 0 100)" "$(rand_range 0 10)" "$(rand_range 0 50)" "$(shuf -n1 -e UP DOWN WAIT)" ;;
                17) print_colored "${WHITE}" "[%s] MUTEX id=%d owner=%d contention=%d%% state=%s\n" "$t" "$(rand_range 0 1000)" "$(rand_range 100 50000)" "$(rand_range 0 100)" "$(shuf -n1 -e LOCKED UNLOCKED CONTENDED)" ;;
            esac
            ;;
        crypto)
            case $((RANDOM % 18)) in
                0) print_colored "${GREEN}" "[%s] CRYPTO SHA=%s KEY=%s IV=%s status=VERIFIED\n" "$t" "$(random_hex)" "$(random_hex)" "$(random_hex)" ;;
                1) print_colored "${CYAN}" "[%s] DNS query=%s.%s.%s response=%s ttl=%d resolver=%s\n" "$t" "$(printf '%x' "$RANDOM")" "$(printf '%x' "$RANDOM")" "$(printf '%x' "$RANDOM")" "$h" "$(rand_range 10 900)" "$target" ;;
                2) printf "[%s] AUTH token=%s session=%s attempts=%d result=%s\n" "$t" "$x" "$(random_hex)" "$(rand_range 1 9)" "$s" ;;
                3) print_colored "${WHITE}" "[%s] OBFUSCATE node=%s mask=%s hash=%s\n" "$t" "$h" "$(shuf -n1 -e XOR AES ROT13 NULL)" "$(random_hex)" ;;
                4) print_colored "${RED}" "[%s] WARNING anomaly=%s entropy=%d.%d%% node=%s severity=%s\n" "$t" "$x" "$(rand_range 0 99)" "$(rand_range 0 99)" "$h" "$action" ;;
                5) print_colored "${MAGENTA}" "[%s] REKEY session=%s nonce=%s state=%s\n" "$t" "$(random_hex)" "$(random_hex)" "$(shuf -n1 -e INIT READY VALIDATING EXPIRED)" ;;
                6) printf "[%s] ROUTE dst=%s via=%s metric=%d hops=%d mtu=%d iface=%s\n" "$t" "$h" "$target" "$(rand_range 0 100)" "$(rand_range 1 12)" "$(rand_range 1200 1700)" "$(shuf -n1 -e eth0 wlan0 tun0 lo rmnet0)" ;;
                7) print_colored "${CYAN}" "[%s] TRACE %s -> %s -> %s -> %s hops=%d latency=%dms\n" "$t" "$h" "$(random_from hosts)" "$(random_from hosts)" "$(random_from hosts)" "$(rand_range 1 12)" "$(rand_range 1 400)" ;;
                8) print_colored "${YELLOW}" "[%s] INDEX shard=%d key=0x%s records=%d segments=%d state=%s\n" "$t" "$(rand_range 0 128)" "$x" "$(rand_range 1000 900000)" "$(rand_range 1 99)" "$s" ;;
                9) printf "[%s] MEMORY addr=0x%s offset=0x%x block=%dKB page=%d dirty=%s\n" "$t" "$x" "$((RANDOM * 16))" "$(rand_range 1 1024)" "$(rand_range 1 99999)" "$(shuf -n1 -e YES NO)" ;;
                10) print_colored "${MAGENTA}" "[%s] TUNNEL id=%s src=%s dst=%s cipher=%s packets=%d bytes=%d state=%s\n" "$t" "$(random_hex)" "$h" "$target" "$(shuf -n1 -e AES CHACHA XOR NULL)" "$(rand_range 0 99999)" "$(rand_range 0 9999999)" "$s" ;;
                11) print_colored "${YELLOW}" "[%s] EXFIL target=%s channel=%s size=%dMB status=%s\n" "$t" "$target" "$(shuf -n1 -e smtp http sftp ftp ssh)" "$(rand_range 1 2048)" "$s" ;;
                12) print_colored "${GREEN}" "[%s] PKI cert=%s issuer=%s valid=%d days status=%s\n" "$t" "$(random_hex)" "$word_a" "$(rand_range 30 3650)" "$(shuf -n1 -e VALID EXPIRED REVOKED)" ;;
                13) print_colored "${CYAN}" "[%s] CERT validation cert=%s chain_len=%d root=%s result=%s\n" "$t" "$(random_hex)" "$(rand_range 1 5)" "$word_a" "$s" ;;
                14) print_colored "${WHITE}" "[%s] SIGNATURE algorithm=%s key_size=%d verified=%s timestamp=%s\n" "$t" "$(shuf -n1 -e RSA ECDSA DSA)" "$(shuf -n1 -e 2048 4096 256 384 521)" "$(shuf -n1 -e YES NO)" "$t" ;;
                15) print_colored "${MAGENTA}" "[%s] NONCE validate challenge=%s response=%s timing=%dms status=%s\n" "$t" "$(random_hex)" "$(random_hex)" "$(rand_range 0 100)" "$s" ;;
                16) print_colored "${YELLOW}" "[%s] HANDSHAKE phase=%s cipher=%s version=%s result=%s\n" "$t" "$(shuf -n1 -e CLIENT_HELLO SERVER_HELLO KEY_EXCHANGE FINISHED)" "$(shuf -n1 -e TLS_AES_256_GCM TLS_CHACHA20_POLY1305)" "$(shuf -n1 -e TLS1.2 TLS1.3)" "$s" ;;
                17) print_colored "${RED}" "[%s] SESSIONKEY derive=%s kdf=%s iterations=%d status=%s\n" "$t" "$(random_hex)" "$(shuf -n1 -e PBKDF2 SCRYPT ARGON2)" "$(rand_range 1000 100000)" "$s" ;;
            esac
            ;;
        stealth)
            case $((RANDOM % 18)) in
                0) print_colored "${RED}" "[%s] CAPTURE iface=%s filter=%s packets=%d\n" "$t" "$(shuf -n1 -e eth0 wlan0 tun0 vpn0 tap0)" "$(shuf -n1 -e dns tcp http udp tls)" "$(rand_range 10 50000)" ;;
                1) print_colored "${CYAN}" "[%s] REPLAY src=%s dst=%s seq=%d delta=%dms\n" "$t" "$h" "$target" "$(rand_range 1 99999)" "$(rand_range 1 500)" ;;
                2) print_colored "${WHITE}" "[%s] OBFUSCATE node=%s mask=%s hash=%s\n" "$t" "$h" "$(shuf -n1 -e XOR AES ROT13 NULL)" "$(random_hex)" ;;
                3) print_colored "${YELLOW}" "[%s] MIGRATE route=%s target=%s status=%s\n" "$t" "$h" "$target" "$(shuf -n1 -e READY ACTIVE FAILOVER REJECTED)" ;;
                4) print_colored "${MAGENTA}" "[%s] REKEY session=%s nonce=%s state=%s\n" "$t" "$(random_hex)" "$(random_hex)" "$(shuf -n1 -e INIT READY VALIDATING EXPIRED)" ;;
                5) printf "[%s] AUTH token=%s session=%s attempts=%d result=%s\n" "$t" "$x" "$(random_hex)" "$(rand_range 1 9)" "$s" ;;
                6) print_colored "${CYAN}" "[%s] TRACE %s -> %s -> %s -> %s hops=%d latency=%dms\n" "$t" "$h" "$(random_from hosts)" "$(random_from hosts)" "$(random_from hosts)" "$(rand_range 1 12)" "$(rand_range 1 400)" ;;
                7) print_colored "${YELLOW}" "[%s] FLOW src=%s dst=%s proto=%s bytes=%d packets=%d path=%s\n" "$t" "$h" "$target" "$(shuf -n1 -e TCP UDP ICMP ESP IPv6)" "$(rand_range 512 5000000)" "$(rand_range 10 9999)" "$(shuf -n1 -e nordic-east us-east-1 transit-gw edge-core)" ;;
                8) print_colored "${RED}" "[%s] ALERT node=%s channel=%d anomaly=0x%s action=%s\n" "$t" "$h" "$(rand_range 0 32)" "$x" "$(shuf -n1 -e DROP RETRY ISOLATE IGNORE TRACE)" ;;
                9) print_colored "${CYAN}" "[%s] DNS query=%s.%s.%s response=%s ttl=%d resolver=%s\n" "$t" "$(printf '%x' "$RANDOM")" "$(printf '%x' "$RANDOM")" "$(printf '%x' "$RANDOM")" "$h" "$(rand_range 10 900)" "$target" ;;
                10) printf "[%s] SIGNAL pid=%d sig=%d action=%s result=%s\n" "$t" "$(rand_range 100 50000)" "$(rand_range 1 64)" "$(shuf -n1 -e SEND DROP IGNORE HANDLE FORWARD)" "$s" ;;
                11) print_colored "${WHITE}" "[%s] SOCKET fd=%d local=%s:%d remote=%s:%d state=%s\n" "$t" "$(rand_range 0 999)" "$h" "$p" "$target" "$(rand_range 20 9000)" "$(shuf -n1 -e LISTEN SYN_SENT ESTABLISHED FIN_WAIT CLOSE_WAIT)" ;;
                12) print_colored "${RED}" "[%s] EXFIL destination=%s method=%s size=%dMB speed=%dMB/s status=%s\n" "$t" "$target" "$(shuf -n1 -e DNS HTTP ICMP DNS-over-HTTPS)" "$(rand_range 10 1000)" "$(rand_range 1 100)" "$s" ;;
                13) print_colored "${MAGENTA}" "[%s] C2C command=%s server=%s channel=%s response_time=%dms\n" "$t" "$(shuf -n1 -e exec download execute callback)" "$target" "$(shuf -n1 -e http slack telegram)" "$(rand_range 100 5000)" ;;
                14) print_colored "${CYAN}" "[%s] BACKDOOR type=%s access_level=%s persistence=%s status=%s\n" "$t" "$(shuf -n1 -e ssh webshell rootkit)" "$(shuf -n1 -e admin root user)" "$(shuf -n1 -e cron systemd registry)" "$s" ;;
                15) print_colored "${YELLOW}" "[%s] PAYLOAD injected=%d pid=%d method=%s encoded=%s\n" "$t" "$(rand_range 1 100)" "$(rand_range 100 50000)" "$(shuf -n1 -e DLL shellcode PE ELF)" "$(shuf -n1 -e base64 xor RC4)" ;;
                16) print_colored "${WHITE}" "[%s] PERSISTENCE mechanism=%s location=%s trigger=%s active=%s\n" "$t" "$(shuf -n1 -e startup autorun scheduled_task cron)" "$word_a" "$(shuf -n1 -e reboot logon startup boot)" "$(shuf -n1 -e YES NO)" ;;
                17) print_colored "${RED}" "[%s] CLEANUP target=%s method=%s logs_purged=%s evidence=%s\n" "$t" "$word_a" "$(shuf -n1 -e shred wipe dban)" "$(rand_range 0 100)%%" "$(shuf -n1 -e minimal complete)" ;;
            esac
            ;;
        tunnel)
            case $((RANDOM % 18)) in
                0) print_colored "${MAGENTA}" "[%s] TUNNEL id=%s src=%s dst=%s cipher=%s packets=%d bytes=%d state=%s\n" "$t" "$(random_hex)" "$h" "$target" "$(shuf -n1 -e AES CHACHA XOR NULL)" "$(rand_range 0 99999)" "$(rand_range 0 9999999)" "$s" ;;
                1) print_colored "${CYAN}" "[%s] FLOW src=%s dst=%s proto=%s bytes=%d packets=%d path=%s\n" "$t" "$h" "$target" "$(shuf -n1 -e TCP UDP ICMP ESP IPv6)" "$(rand_range 512 5000000)" "$(rand_range 10 9999)" "$(shuf -n1 -e nordic-east us-east-1 transit-gw edge-core)" ;;
                2) print_colored "${YELLOW}" "[%s] MIGRATE route=%s target=%s status=%s\n" "$t" "$h" "$target" "$(shuf -n1 -e READY ACTIVE FAILOVER REJECTED)" ;;
                3) print_colored "${MAGENTA}" "[%s] REPLAY src=%s dst=%s seq=%d delta=%dms\n" "$t" "$h" "$target" "$(rand_range 1 99999)" "$(rand_range 1 500)" ;;
                4) print_colored "${CYAN}" "[%s] TRACE %s -> %s -> %s -> %s hops=%d latency=%dms\n" "$t" "$h" "$(random_from hosts)" "$(random_from hosts)" "$(random_from hosts)" "$(rand_range 1 12)" "$(rand_range 1 400)" ;;
                5) print_colored "${WHITE}" "[%s] SOCKET fd=%d local=%s:%d remote=%s:%d state=%s\n" "$t" "$(rand_range 0 999)" "$h" "$p" "$target" "$(rand_range 20 9000)" "$(shuf -n1 -e LISTEN SYN_SENT ESTABLISHED FIN_WAIT CLOSE_WAIT)" ;;
                6) print_colored "${RED}" "[%s] CAPTURE iface=%s filter=%s packets=%d\n" "$t" "$(shuf -n1 -e eth0 wlan0 tun0 vpn0 tap0)" "$(shuf -n1 -e dns tcp http udp tls)" "$(rand_range 10 50000)" ;;
                7) print_colored "${GREEN}" "[%s] CRYPTO SHA=%s KEY=%s IV=%s status=VERIFIED\n" "$t" "$(random_hex)" "$(random_hex)" "$(random_hex)" ;;
                8) print_colored "${YELLOW}" "[%s] INDEX shard=%d key=0x%s records=%d segments=%d state=%s\n" "$t" "$(rand_range 0 128)" "$x" "$(rand_range 1000 900000)" "$(rand_range 1 99)" "$s" ;;
                9) printf "[%s] ROUTE dst=%s via=%s metric=%d hops=%d mtu=%d iface=%s\n" "$t" "$h" "$target" "$(rand_range 0 100)" "$(rand_range 1 12)" "$(rand_range 1200 1700)" "$(shuf -n1 -e eth0 wlan0 tun0 lo rmnet0)" ;;
                10) print_colored "${MAGENTA}" "[%s] REKEY session=%s nonce=%s state=%s\n" "$t" "$(random_hex)" "$(random_hex)" "$(shuf -n1 -e INIT READY VALIDATING EXPIRED)" ;;
                11) print_colored "${YELLOW}" "[%s] EXFIL target=%s channel=%s size=%dMB status=%s\n" "$t" "$target" "$(shuf -n1 -e smtp http sftp ftp ssh)" "$(rand_range 1 2048)" "$s" ;;
                12) print_colored "${CYAN}" "[%s] BRIDGE port1=%s port2=%s vlan=%d mtu=%d traffic=%dMB/s\n" "$t" "$(shuf -n1 -e eth0 eth1 eth2)" "$(shuf -n1 -e tun0 tap0 vpn0)" "$(rand_range 1 4094)" "$(rand_range 1500 9000)" "$(rand_range 10 1000)" ;;
                13) print_colored "${YELLOW}" "[%s] PROXY upstream=%s method=%s compression=%s latency=%dms\n" "$t" "$target" "$(shuf -n1 -e HTTP SOCKS5 CONNECT)" "$(shuf -n1 -e gzip deflate none)" "$(rand_range 1 200)" ;;
                14) print_colored "${WHITE}" "[%s] LOAD_BALANCE pool=%s active=%d inactive=%d rr_index=%d threshold=%d%%\n" "$t" "$word_a" "$(rand_range 1 10)" "$(rand_range 0 5)" "$(rand_range 0 10)" "$(rand_range 50 99)" ;;
                15) print_colored "${MAGENTA}" "[%s] FAILOVER status=%s from=%s to=%s failures=%d recovery_time=%dms\n" "$t" "$(shuf -n1 -e TRIGGERED COMPLETED ROLLING_BACK)" "$h" "$target" "$(rand_range 1 10)" "$(rand_range 1000 10000)" ;;
                16) print_colored "${RED}" "[%s] CONGESTION detection=%s threshold=%dMB/s current=%dMB/s action=%s\n" "$t" "$(shuf -n1 -e buffer_depth packet_loss latency_spike)" "$(rand_range 500 5000)" "$(rand_range 100 6000)" "$(shuf -n1 -e throttle reroute drop_low_priority)" ;;
                17) print_colored "${GREEN}" "[%s] BURST mode=%s multiplier=%d.%dx duration=%dms throughput=%dMB/s\n" "$t" "$(shuf -n1 -e emergency peak_traffic priority_acceleration)" "$(rand_range 1 5)" "$(rand_range 0 9)" "$(rand_range 100 5000)" "$(rand_range 100 10000)" ;;
            esac
            ;;
        *)
            print_colored "${GREEN}" "[%s] %-10s target=%-15s port=%-5s status=[%s] ref=0x%s\n" "$t" "$a" "$h" "$p" "$s" "$x" ;;
    esac
    
    line_count=$((line_count + 1))
    
    if [[ "$show_progress" == true ]] && [[ $initial_limit -gt 0 ]]; then
        show_progress_bar "$line_count" "$initial_limit" "$mode_name"
    fi
    
    if [[ $limit -gt 0 ]]; then
        limit=$((limit - 1))
        if [[ $limit -eq 0 ]]; then
            if [[ "$show_progress" == true ]]; then
                printf '\n' >&2
            fi
            exit 0
        fi
    fi

    if [[ -n "${timeout_seconds:-}" ]] && (( $(date +%s) >= end_epoch )); then
        if [[ "$show_progress" == true ]]; then
            printf '\n' >&2
        fi
        exit 0
    fi

    sleep "$interval"
done

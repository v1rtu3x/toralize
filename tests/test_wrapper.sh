#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmpdir="$(mktemp -d)"
server_pid=""
cleanup() {
    if [[ -n "$server_pid" ]]; then
        kill "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
    fi
    rm -rf -- "$tmpdir"
}
trap cleanup EXIT

bash -n "$ROOT/toralize"
if command -v shellcheck >/dev/null 2>&1; then
    shellcheck "$ROOT/toralize"
fi

cat > "$tmpdir/connect_fixture.c" <<'EOF'
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc < 2) {
        return 64;
    }

    int expected_refusal = argc > 2 && strcmp(argv[2], "expect-refusal") == 0;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        perror("socket");
        return 2;
    }

    struct sockaddr_in target = {0};
    target.sin_family = AF_INET;
    target.sin_port = htons((unsigned short)strtoul(argv[1], NULL, 10));
    if (inet_pton(AF_INET, "127.0.0.1", &target.sin_addr) != 1) {
        return 2;
    }

    if (connect(fd, (struct sockaddr *)&target, sizeof(target)) < 0) {
        int status = expected_refusal ? 0 : 2;
        if (!expected_refusal) {
            perror("connect");
        }
        close(fd);
        return status;
    }
    if (expected_refusal) {
        close(fd);
        return 3;
    }

    char buffer[64];
    ssize_t received = read(fd, buffer, sizeof(buffer));
    if (received <= 0) {
        perror("read");
        close(fd);
        return 4;
    }
    if (write(STDOUT_FILENO, buffer, (size_t)received) != received) {
        perror("write");
        close(fd);
        return 5;
    }
    close(fd);
    return 0;
}
EOF

cc -std=c11 -Wall -Wextra "$tmpdir/connect_fixture.c" -o "$tmpdir/connect_fixture"

cat > "$tmpdir/proxy.py" <<'EOF'
import socket
import struct
import sys
import threading
from pathlib import Path

info_path = Path(sys.argv[1])
target_listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
target_listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
target_listener.bind(("127.0.0.1", 0))
target_listener.listen(1)

proxy_listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
proxy_listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
proxy_listener.bind(("127.0.0.1", 0))
proxy_listener.listen(2)
info_path.write_text(
    f"{proxy_listener.getsockname()[1]} {target_listener.getsockname()[1]}\n",
    encoding="ascii",
)


def serve_target():
    connection, _ = target_listener.accept()
    with connection:
        connection.sendall(b"proxy-target-ok\n")
    target_listener.close()


threading.Thread(target=serve_target, daemon=True).start()


def read_request(connection):
    request = bytearray()
    while len(request) < 16:
        chunk = connection.recv(16 - len(request))
        if not chunk:
            raise RuntimeError("short SOCKS4 request")
        request.extend(chunk)
    return bytes(request)


for _ in range(2):
    connection, _ = proxy_listener.accept()
    with connection:
        request = read_request(connection)
        port = struct.unpack("!H", request[2:4])[0]
        address = socket.inet_ntoa(request[4:8])
        try:
            upstream = socket.create_connection((address, port), timeout=2)
        except OSError:
            connection.sendall(struct.pack("!BBHI", 0, 91, 0, 0))
            continue

        with upstream:
            address_value = struct.unpack("!I", request[4:8])[0]
            connection.sendall(struct.pack("!BBHI", 0, 90, port, address_value))
            while True:
                chunk = upstream.recv(4096)
                if not chunk:
                    break
                connection.sendall(chunk)

proxy_listener.close()
EOF

python3 "$tmpdir/proxy.py" "$tmpdir/ports" >"$tmpdir/proxy.log" 2>&1 &
server_pid=$!
for _ in {1..100}; do
    [[ -s "$tmpdir/ports" ]] && break
    sleep 0.02
done
read -r proxy_port target_port < "$tmpdir/ports"

make -C "$ROOT" CPPFLAGS="-DPROXYPORT=$proxy_port"

caller_preload_set=${LD_PRELOAD+x}
caller_preload_value=${LD_PRELOAD-}
# The nested shell must expand $1/$2, not the outer test shell.
# shellcheck disable=SC2016
arguments="$("$ROOT/toralize" /bin/sh -c 'printf "<%s>|<%s>" "$1" "$2"' sh 'arg with spaces' 'a*b')"
[[ "$arguments" == '<arg with spaces>|<a*b>' ]]
if "$ROOT/toralize" /bin/sh -c 'exit 37'; then
    echo "child unexpectedly succeeded" >&2
    exit 1
else
    [[ $? -eq 37 ]]
fi
if TORALIZE_LIBRARY="$tmpdir/missing.so" "$ROOT/toralize" true; then
    echo "missing library unexpectedly succeeded" >&2
    exit 1
else
    [[ $? -eq 78 ]]
fi

success_output="$("$ROOT/toralize" "$tmpdir/connect_fixture" "$target_port")"
grep -Fq 'proxy-target-ok' <<<"$success_output"
"$ROOT/toralize" "$tmpdir/connect_fixture" "$target_port" expect-refusal

if [[ ${LD_PRELOAD+x} != "$caller_preload_set" || ${LD_PRELOAD-} != "$caller_preload_value" ]]; then
    echo "caller LD_PRELOAD changed" >&2
    exit 1
fi

wait "$server_pid"
server_pid=""
echo "toralize wrapper and local SOCKS4 success/refusal checks passed"

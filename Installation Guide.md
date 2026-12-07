# Installation and use

## 1. Clone and build

```bash
git clone https://github.com/v1rtu3x/toralize.git
cd toralize
make
```

The build produces `toralize.so`. It is generated from source and is not tracked. The wrapper is the tracked file named `toralize`, not `toralize.sh`.

## 2. Run one command

The wrapper expects the command to run after it, not a target IP and port as separate wrapper arguments:

```bash
./toralize /path/to/program arg1 "argument with spaces"
```

The default library path is `toralize.so` beside the wrapper. To keep the wrapper elsewhere or select a rebuilt library explicitly:

```bash
TORALIZE_LIBRARY=/absolute/path/to/toralize.so /absolute/path/to/toralize /path/to/program
```

For compatibility, `TORALIZE_PATH=/absolute/path/to/directory/` selects `toralize.so` in that directory. The wrapper validates the file before starting the child and returns 78 if it is missing or unreadable.

## 3. Supported proxy scope

The C interposer requests a TCP SOCKS4 `CONNECT` through `127.0.0.1:9050` for an IPv4 destination supplied by the child’s `connect()` call. Start and configure a local proxy you own before testing. The implementation does not provide SOCKS4a, IPv6, UDP, authentication, DNS privacy, or anonymity guarantees, and it does not send HTTP requests itself.

`LD_PRELOAD` is set only for the wrapped process. Quoted arguments are preserved and the child’s exit status is returned. The caller’s environment is unchanged after the wrapper exits.

## 4. Cleanup

Rebuild after source changes with `make`; remove generated outputs with:

```bash
rm -f toralize.so
```

The repository ignores `toralize.so`, so a clean checkout remains source-only while the library stays reproducible.

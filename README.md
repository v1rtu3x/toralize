# Toralize

Toralize is a small Linux/GNU user-space demonstration of an `LD_PRELOAD` wrapper and SOCKS4 `CONNECT` request. The wrapper confines the preload to one child process, and the interposed `connect()` asks the proxy at `127.0.0.1:9050` to connect to the child’s IPv4 destination.

> **Scope:** this is an educational proxying experiment, not an anonymity or all-protocol tool. It does not establish DNS privacy, support UDP, implement SOCKS4a, or prove that every application is proxy-safe.

## Build

From the repository root:

```bash
make
```

The `Makefile` builds `toralize.so` from `toralize.c`. The shared object is a generated build output and is intentionally ignored; rebuild it from source whenever needed.

## Wrapper interface

The tracked executable is `./toralize`—there is no `toralize.sh` file. It runs one command with the preload applied:

```bash
./toralize <command> [argument ...]
```

By default the wrapper loads `toralize.so` beside itself. Override that file with an absolute path:

```bash
TORALIZE_LIBRARY=/absolute/path/to/toralize.so ./toralize /path/to/program arg1 "argument with spaces"
```

The historical `TORALIZE_PATH=/absolute/path/to/directory/` directory override is also accepted. The wrapper checks that the resulting file is readable, preserves quoted arguments with `"$@"`, returns the child’s exit status, and leaves the caller’s `LD_PRELOAD` unchanged. A missing library is a configuration error and exits with status 78; invoking the wrapper without a command exits with status 64.

No installation into `/usr/bin` is required. Keeping the wrapper and library together avoids a stale loader path. If you choose another location, use `TORALIZE_LIBRARY` rather than editing the wrapper.

## Proxy contract and limits

The current C implementation is compiled for POSIX/Linux with `gcc`/`cc`, `dlopen`-style symbol lookup, `LD_PRELOAD`, and IPv4 `sockaddr_in` calls. It expects a SOCKS4 proxy at `127.0.0.1:9050`; the proxy response byte `90` means success. The target application must call the normal IPv4 `connect()` path for this interposer to see it.

The code does not send an HTTP `HEAD` request. It only forwards the connected socket; any application protocol bytes come from the wrapped command. The implementation is not a general SOCKS client: numeric IPv4 destinations, TCP `CONNECT`, and a local proxy are the tested scope. DNS resolution, SOCKS4a, UDP, IPv6, proxy authentication, and anonymity guarantees are unsupported.

## Bounded local check

Use only a proxy and target you control. A small SOCKS4 test endpoint can return a success or refusal response; the repository’s C regression fixture checks both outcomes and reads a loopback payload on success. A success response proves only that this narrow request/response path works for the fixture, not that arbitrary applications or protocols are covered.

Run the syntax/build checks from the repository root:

```bash
bash -n toralize
make
```

The generated `toralize.so` is not committed. See [Installation Guide.md](Installation%20Guide.md) for the same interface in a step-by-step form.

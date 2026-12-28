#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""tcp-table-room: a socket whose state changes between the two passes of get_tcp_connections does not end the server.

Compiles the whole of wine/server/sock.c for this Mac with stand-ins for the server around it; the sockets are real ones."""
from pathlib import Path
import os, re, subprocess, sys, tempfile

R = Path(__file__).resolve().parents[2]
SRC = r"""
#include "sock.c"
struct thread *current;
static struct sock socks[3];
static int pass, listening[2][3], fds[2];
static union tcp_connection out[8];
int get_unix_fd( struct fd *fd ) { return fds[listening[pass][(size_t)fd - 1]]; }
void enum_handles_of_type( const struct object_ops *ops, int (*cb)(struct process *, struct object *, void *), void *user )
{ static struct process process; for (int i = 0; i < 3; i++) cb( &process, &socks[i].obj, user ); pass++; }
void *set_reply_data_size( data_size_t size ) { memset( out, 0xaa, sizeof(out) ); return size ? out : NULL; }
int main( int argc, char **argv )
{
    struct get_tcp_connections_request req = { .state_filter = MIB_TCP_STATE_LISTEN };
    struct get_tcp_connections_reply reply = { 0 };
    struct sockaddr_in any = { .sin_family = AF_INET };
    int i, p, filled = 0;
    current = calloc( 1, sizeof(*current) );
    ((union generic_request *)&current->req)->request_header.reply_size = sizeof(out);
    fds[0] = socket( AF_INET, SOCK_STREAM, 0 );
    fds[1] = socket( AF_INET, SOCK_STREAM, 0 );
    if (bind( fds[1], (struct sockaddr *)&any, sizeof(any) ) || listen( fds[1], 1 )) return 9;
    for (i = 0; i < 3; i++)
    {
        socks[i].obj.ops = &sock_ops; socks[i].type = WS_SOCK_STREAM; socks[i].family = WS_AF_INET; socks[i].fd = (struct fd *)(size_t)(i + 1);
        for (p = 0; p < 2; p++) listening[p][i] = argv[p + 1][i] == 'L';
    }
    req_get_tcp_connections( &req, &reply );
    for (i = 0; i < 3; i++) filled += out[i].common.family == WS_AF_INET;
    printf( "count %u filled %d", reply.count, filled );
    return 0;
}
"""
bad = 0
with tempfile.TemporaryDirectory() as t:
    Path(t, "t.c").write_text(SRC)
    inc = ["server", "include", "include/wine", "build-macos/include"]
    clang = ["xcrun", "-sdk", "macosx", "clang", "-arch", "arm64"]
    subprocess.run([*clang, "-w", "-D__WINESRC__", "-DWINE_UNIX_LIB", "-D_NTSYSTEM_",
                    "-Wno-implicit-function-declaration", *[f"-I{R}/wine/{i}" for i in inc], f"-I{R}/build/wineserver",
                    "-c", "-o", t + "/t.o", t + "/t.c"], check=True)
    # the rest of the server, which this request does not reach: a function that returns 0 for each missing symbol
    missing = subprocess.run([*clang, "-o", t + "/t", t + "/t.o"], capture_output=True, text=True).stderr
    Path(t, "rest.c").write_text("".join(f"long {n}(void) {{ return 0; }}\n" for n in re.findall(r'^  "_(\w+)", referenced from', missing, re.M)))
    subprocess.run([*clang, "-w", "-o", t + "/t", t + "/t.o", t + "/rest.c"], check=True)
    for off, first, second, want in ((None, "LL.", "LL.", "count 2 filled 2"), (None, "LL.", "LLL", "count 2 filled 2"),
                                     (None, "LLL", "LL.", "count 2 filled 2"), ("0", "LL.", "LLL", "ended")):
        env = {k: v for k, v in os.environ.items() if k != "MADEIRA_TCP_TABLE_ROOM"}
        if off:
            env["MADEIRA_TCP_TABLE_ROOM"] = off
        r = subprocess.run([t + "/t", first, second], env=env, capture_output=True, text=True, timeout=20)
        got = r.stdout if not r.returncode else "ended"
        bad += got != want
        print(("ok   " if got == want else "FAIL ") + f"{first} then {second}, switch {off}: {got}" + ("" if got == want else r.stderr[-300:]))
sys.exit(bool(bad))

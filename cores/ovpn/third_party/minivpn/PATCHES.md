# ooni/minivpn v0.0.7 (commit 5254d6892315db9d6c9b325d2575f1d7700828ee), patched for Neon VPN

Source: https://github.com/ooni/minivpn, GPL-3.0-or-later (see LICENSE). Only the library packages
(`internal/`, `pkg/`) are kept; tests, docker integration, `cmd/`, `examples/`, `extras/` and
`obfs4/` were removed. Changes:

1. `internal/tlssession/tlshandshake.go`: the custom certificate check also uses the intermediate
   certificates sent by the server (`opts.Intermediates`). Without it every VPN Gate server failed
   with "x509: certificate signed by unknown authority", because their configs pin only the root
   (ISRG Root X1) and the server sends leaf + intermediate.
2. `internal/tlssession/tlssession.go`: any TLS / authentication failure (bad auth, certificate
   error, handshake error) ends the session at once through `sessionManager.Failure`, so the
   engine moves to the next server instead of waiting for the handshake timeout.
3. Data packets: P_DATA_V2 (with peer-id) only when the server pushed a `peer-id`, otherwise
   P_DATA_V1 (`model/tunnelinfo.go` UsePeerID, `tlssession/controlmsg.go`, `session/manager.go`,
   `datachannel/write.go`, `datachannel/read.go`, `datachannel/controller.go`, `model/packet.go`).
   Upstream always sent P_DATA_V2, which SoftEther (VPN Gate) servers ignore: the session came up
   but no packet ever got through.
4. `internal/tun/tun.go`: when the workers shut down on their own (server closed the link), the
   TUN is closed too, so `Read`/`Write` fail at once instead of blocking forever.

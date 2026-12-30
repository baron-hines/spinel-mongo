# Spike: SRV and TXT lookups on Spinel

`mongodb+srv://` strings need two DNS lookups: the servers from an SRV
record, and `authSource` and `replicaSet` from a TXT record. Spinel's
`resolv` package only looks up addresses. Can a compiled program do the
rest in Ruby?

**Yes**, over Spinel's `UDPSocket`, and over TCP when a reply is too big for
UDP. The code is now the driver's, in [`mongo/srv.rb`](../../mongo/srv.rb).
What stays here is the comparison with Ruby's `Resolv::DNS`, which the mongo
gem uses:

```
sh spikes/srv/run.sh                              # against a stub DNS server
sh spikes/srv/run.sh test5.test.build.10gen.cc    # and a real host
```

The script runs [`lookup.rb`](lookup.rb) compiled and under CRuby against
[`stub.rb`](stub.rb), and compares both with `Resolv::DNS`. They agree on
compressed names, 40 records over TCP, split and repeated TXT records, a
CNAME, names with no records, and forged replies. The real host is one
MongoDB publishes for driver tests.

They differ on purpose where `Resolv::DNS` hides a problem:

- It answers a timeout or a server error with no records. The driver raises
  with the reason ([`failures.expected`](failures.expected)).
- It can take part of a record as the whole of it. The driver raises.
- It can wait far past its timeout for a TCP connection. The driver doesn't.

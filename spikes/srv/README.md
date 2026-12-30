# Spike: SRV and TXT lookups on Spinel

`mongodb+srv://` strings need two DNS lookups: the servers from an SRV
record, and `authSource` and `replicaSet` from a TXT record. Spinel's
`resolv` package only looks up addresses. Can a compiled program do the
rest in Ruby?

**Yes.** [`dns.rb`](dns.rb) does both over Spinel's `UDPSocket`, and over
TCP when a reply is too big for UDP. Phase 16 can be built on it, with no
change to Spinel and no C.

```
sh spikes/srv/run.sh                              # against a stub DNS server
sh spikes/srv/run.sh test5.test.build.10gen.cc    # and a real host
```

The script runs [`lookup.rb`](lookup.rb) compiled and under CRuby against
[`stub.rb`](stub.rb), and compares both with Ruby's `Resolv::DNS`, which the
mongo gem uses. They agree on compressed names, 40 records over TCP, split
and repeated TXT records, a CNAME, names with no records, and forged
replies. The real host is one MongoDB publishes for driver tests; its
records read the same through all of them.

Tried on Spinel f70fa4ba and on 7181da6, the one CI pins.

## What Phase 16 has to decide

- **A failed lookup.** `Resolv::DNS` answers a timeout or a server error with
  no records, so the gem reports a DNS outage as `NoSRVRecords`, and connects
  without the TXT record's `authSource` if only that lookup fails. `dns.rb`
  raises with the reason instead ([`failures.expected`](failures.expected)).
- **A reply cut short.** `Resolv::DNS` can take part of a record as the whole
  of it. `dns.rb` raises.
- **Search domains.** `Resolv::DNS` also tries the `search` domains in
  `/etc/resolv.conf`. `dns.rb` doesn't: the names in these strings are
  complete.
- **Retries.** `dns.rb` asks each nameserver once.

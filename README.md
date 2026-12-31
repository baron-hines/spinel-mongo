# mongo (spinel-mongo)

A pure Spinel-Ruby MongoDB driver, for programs compiled by
[Spinel](https://github.com/matz/spinel). It is a subset-compatible port
of the [`mongo`](https://rubygems.org/gems/mongo) gem: the package is
`mongo`, a program says `require "mongo"`, and the classes, methods and
errors it has are the gem's, so the same code runs under CRuby against
the real gem.

It is built like its siblings
[spinel-pg](https://github.com/rubys/spinel-pg) and
[spinel-redis](https://github.com/rubys/spinel-redis): BSON and the
`OP_MSG` wire protocol as pure functions, an incremental frame parser, a
client core over an injected transport (so the same tests run under CRuby
and compiled), and a thin transport over Spinel's `sp_net` sockets.

**Status: v0.3.2.** BSON, the wire layer, the connection, SCRAM, the
client and collection API, indexes, `mongodb://` and `mongodb+srv://`
URIs, threads and forks, TLS, and seed lists that find a replica set's
primary.

```ruby
require "mongo"

client = Mongo::Client.new("mongodb://app:secret@127.0.0.1:27017/railyard?authSource=admin")
locos = client[:locomotives]
id = locos.insert_one({ "name" => "Big Boy", "wheels" => 24 }).inserted_id
locos.find({ "wheels" => { "$gt" => 12 } }).sort({ "wheels" => -1 }).limit(5).each do |doc|
  puts doc["name"]
end
locos.update_one({ "_id" => id }, { "$set" => { "retired" => true } })
locos.count_documents({ "retired" => true })   # => 1
```

`examples/` has whole programs: [`quickstart.rb`](examples/quickstart.rb)
(writes, queries, updates, deletes and a server error) and
[`threads.rb`](examples/threads.rb) (threads sharing one client).
[`mongoid_store.rb`](examples/mongoid_store.rb) is the code
[Roundhouse](https://github.com/roundhouse-rb/roundhouse) will generate for
a Mongoid model, written by hand, and
[`mongoid_store_diff.rb`](examples/mongoid_store_diff.rb) checks that it
leaves the documents Mongoid leaves. Each reads `MONGODB_URI` and runs
compiled or under CRuby with the gem:

```sh
spinel $(spin flags) -I . examples/quickstart.rb -o build/quickstart
MONGODB_URI=mongodb://127.0.0.1:27017/examples build/quickstart
```

## Releases

v0.1.0, one server, given as a URI or as `["host:port"]`:

- BSON: double, string, document, array, binary, ObjectId, boolean, UTC
  datetime, null, int32 and int64, byte-identical to the bson gem.
- `OP_MSG`, the `hello` handshake, SCRAM-SHA-256 and SCRAM-SHA-1.
- `insert_one`/`insert_many`, `find` with `sort`/`limit`/`skip`/
  `projection`/`batch_size` and cursors, `update_one`/`update_many`,
  `replace_one`, `delete_one`/`delete_many`, `count_documents`,
  `estimated_document_count`, `distinct`, `drop`, `Database#command`.
- The gem's error classes, with the server's code and code name.
- One connection per client, shared by threads a round trip at a time,
  and a new one in a forked child.

v0.2.0, TLS and replica sets:

- TLS through Spinel's bundled `openssl` package, behind
  `require "mongo/tls"` so programs without TLS don't link libssl. The
  server's certificate and hostname are verified against the system's
  trust store or `tlsCAFile`.
- Seed lists of several hosts: the client finds a replica set's primary
  and follows it when it steps down.
- `BSON::Timestamp`, which every reply from a replica set member carries.

v0.2.0 is tested against a local `mongod` with TLS and a local
three-member replica set, not yet against a hosted service such as
MongoDB Atlas.

v0.3.0, what Mongoid sends:

- `mongodb+srv://` strings, such as MongoDB Atlas gives. They haven't
  been tried against Atlas yet.
- `Collection#indexes`, with `create_one`, `create_many`, `drop_one`,
  `drop_all`, `each` and `to_a`.
- `BSON::Decimal128`, from a String or a `BigDecimal`.
- `sig/mongo.rbs`, types for the methods Roundhouse's generated code calls.

Not planned: sessions and transactions, change streams, GridFS, general
aggregation, and more. The full list is in
[UNPLANNED_FEATURES.md](UNPLANNED_FEATURES.md).

## Installing

Depend on a release by its tag in `spin.toml`:

```toml
[dependencies]
mongo = { git = "https://github.com/baron-hines/spinel-mongo", ref = "v0.3.2" }
```

Versions follow SemVer, 0.x until the API settles. Each release is a
`vX.Y.Z` tag on `main` with a GitHub release, and `CHANGELOG.md` says what
changed.

## Tests

```sh
spin test        # every test, compiled; some under CRuby too
sh oracle/run.sh # every flow with a twin, through the real gems
sh examples/run.sh # every example, compiled and through the gem
```

Tests with no committed `.expected` snapshot run compiled and under CRuby,
and the two outputs must be identical. Tests with a snapshot run compiled
and are diffed against it; `spin test --regen` takes snapshots from
CRuby. Live tests can't run under CRuby, since the transport binds
Spinel's sockets, so their snapshots come from the compiled run and the
oracle checks them. They need `mongod` on PATH.

`.devcontainer/` has everything the tests need, at CI's versions: Ruby,
Spinel, `mongod` and the gems. Open the repo in it from VS Code (Dev
Containers: Reopen in Container), Codespaces or Coder. The first build
compiles Spinel, so it takes a few minutes.

The oracle checks the snapshots against the reference implementations.
A flow `test/<flow>_test.rb` with a snapshot has a twin,
`oracle/<flow>.rb`, that does the same through the `bson` gem (5.2.0) or
the `mongo` gem (2.26.0), and `oracle/run.sh` diffs each twin's output
against `test/<flow>_test.rb.expected`. So the BSON snapshots are bytes
and values the gem produces too. Live commands aren't compared byte for
byte, since the gem adds a session id that this driver doesn't send.

| Flow | Checks |
|---|---|
| `bson_encode` | 14 documents (commands, replies, every type and number edge) encode to the gem's bytes |
| `bson_decode` | The same bytes decode to the gem's values and classes, and Symbol keys read a `BSON::Document` |
| `bson_decimal128` | Decimal128 from 94 strings, 10 raw values and 12 `BigDecimal`s: zeros, NaN, infinities, the exponent limits, 34 digits and what doesn't fit, with the gem's bytes, strings and errors |
| `bson_malformed` | 19 kinds of malformed input raise the gem's error classes, never read past the end |
| `bson_unencodable` | 11 documents with invalid text raise the gem's error classes instead of being written |
| `wire_msg` | 8 `OP_MSG` requests, with and without a kind 1 section, match the bytes of the gem's `Mongo::Protocol::Msg` |
| `connection_live` | Against a real `mongod`: the handshake's limits, `ping`, an unknown command, a duplicate key, a bulk write with two, a read back, a command past `socket_timeout`, a refused connect, each raising the gem's class and message |
| `auth_live` | Against a `mongod` started with `--auth`: SCRAM-SHA-256 and SCRAM-SHA-1, chosen and negotiated, a wrong password, the wrong `authSource`, SCRAM-SHA-256 for a user without it, a command before any login and one outside the user's role, each with the gem's class and message |
| `crud_live` | Through `Mongo::Client`: `insert_many`, a find in batches of one, `count_documents`, `update_one`, `delete_one`, a duplicate key, an unknown command and a read back |
| `cursors_live` | 250 documents read in batches of 100 (the `getMore`s counted by `serverStatus`), sort with skip and limit, a limit past the first batch, `first`, projection, `count_documents` with and without skip and limit, `estimated_document_count`, `distinct`, the update and delete results, `collection_names` and `drop` |
| `bulk_live` | `insert_many` of 120,000 documents in two insert commands, ordered and unordered duplicate keys raising `BulkWriteError` with the gem's message and result, and the 16 MiB limit to the byte |
| `uri` | 96 connection strings read as the gem's `Mongo::URI` reads them, 40 of them `mongodb+srv://` with scripted DNS answers: hosts, percent-decoded credentials and database, the options the driver uses, and the gem's error messages |
| `threads_live` | Eight threads insert 1,000 documents each through one client, beside a CPU-bound thread; every insert lands once |
| `fork_live` | A parent connects, then two forked workers write through the client they inherited, each on its own new connection, and the parent's connection still works after them |
| `restart_live` | The server restarts between two commands and the second succeeds; while it is down a command raises `NoServerAvailable`, and once it is back the next succeeds |
| `indexes_live` | `create_one` and `create_many` with each option, the indexes listed in one batch and in several, `drop_one` by name and by keys, `drop_all`, and the failures: a missing collection, a unique index over duplicates, a write one refuses, the same keys under another name, an index that isn't there |
| `mongoid_census_live` | Every command Mongoid 9.1.1 sends for what Roundhouse will support, sent again through `Database#command`: the same bytes and the same replies |

The last one replays [`test/mongoid/census.txt`](test/mongoid/census.txt),
which `oracle/mongoid_census.rb` records from Mongoid itself.
[`test/mongoid/README.md`](test/mongoid/README.md) lists what is in it and
what the driver has for each part. Recording it is the one thing that
needs the `mongoid` gem, which stays in a bundle of its own:

```sh
export BUNDLE_PATH=$HOME/.cache/spinel-mongo-oracle-gems  # outside the checkout
BUNDLE_GEMFILE=oracle/Gemfile bundle install
sh oracle/run.sh
```

`test/bson_values_test.rb` is dual-runtime: ObjectId generation, the
value classes, Document, number and string round trips, and the left-out
types. So is `test/wire_parser_test.rb`: the frame parser over a scripted
byte stream, with replies split at every awkward boundary, 500 in one
read, and 15 kinds of malformed reply. And `test/connection_test.rb`: the
connection over a scripted transport, with the handshake, each kind of
failed reply and each way a connection breaks. And `test/scram_test.rb`:
SHA-1, SHA-256, HMAC and PBKDF2 against published vectors, the whole
exchanges from RFC 7677, RFC 5802 and MongoDB's auth spec, each check on
the server's messages, and logins against a scripted server that does
the server side of SCRAM. And `test/client_test.rb`: the client,
database, collection, view and cursor against a pretend `mongod` with
small limits, with the commands each method sends, `insert_many` split by
batch and message size, cursors closed after a limit or a `break`, write
errors, the index commands byte for byte against those Mongoid sent in the
census, a connection opened again after it breaks or the server
restarts, and clients made from URI strings. And
`test/object_id_threads_test.rb`: 160,000 ObjectIds drawn by eight
threads at once, all distinct.

`test/timeouts_live_test.rb` checks that `connect_timeout` and
`socket_timeout` give up within a second of their setting, against
listeners that never accept. It has a snapshot but no twin: the gem
raises the same `Mongo::Error::NoServerAvailable`, but only after its
server selection loop. `test/kill_cursors_live_test.rb` checks that a
cursor left early (a `break`, a raise, `first`, a limit) is closed on the
server, by `serverStatus`'s count of open cursors. It has no twin either:
the gem closes such a cursor only when Ruby collects the cursor object.

`examples/run.sh` compiles each example, runs it against a `mongod` of
its own, runs it again under CRuby against the `mongo` gem, and diffs
the two outputs, so the examples stay the gem's API as well as this
driver's.

`mongoid_store_diff.rb` also compares the example with Mongoid. The census
has 156 steps that touch shipments or send nothing, and it runs 100 of
them. For each it runs the commands Mongoid sent in a database of their own,
and the two must read the same, leave the same documents (values, field
order and BSON types at every depth) and send the same commands on
shipments, as the server logs them. Ids are compared by where they first
appear, and `created_at` and `updated_at` by the step they were written in.
It prints the other 56 with the reason each isn't run: indexes, validation,
a batch size, projections, a delete by filter, embedded documents built first
and saved later, changed, removed or searched in memory, nested attributes,
and relations. The list has each step's full name, so a step on shipments
that is neither run nor listed fails it.

[`sig/mongo.rbs`](sig/mongo.rbs) types the driver methods those two
examples call, for Roundhouse to copy. `spin` gives it to the compiler for
everything built in this repo. `test/sig_test.rb` calls each method on the
driver, through a pretend `mongod`, and fails if its arguments, block or
result break its type, or if no call shows one side of a union or of an
optional type. `examples/run.sh` fails if the two examples call a method of
the gem that isn't in it, or call one outside its types. Neither finds a type
that is wider than it need be and still true (`Numeric` for `Integer`), or a
wrong type inside a `Hash[..., untyped]`.

Live tests start their own `mongod` (with test commands on, for
`sleep`) on a private port with a throwaway `--dbpath` under
`build/live/`, and stop it when they finish.

CI builds Spinel at a pinned commit on every pull request, and Spinel's
`master` once a week.

## Exclusion ledger

What the gem has and this driver doesn't, as it lands. What the gems
support that this driver has no plan to add, and where it differs from
them on purpose, is in [UNPLANNED_FEATURES.md](UNPLANNED_FEATURES.md).

**BSON**

- Decoding the types below raises `BSON::Error::UnsupportedType`, and
  they have no Ruby classes to encode from: regular expressions
  (`BSON::Regexp::Raw`), JavaScript with or without scope, MinKey and MaxKey, DBPointer, undefined and the BSON
  symbol type. A Symbol value is written as a string, as the gem writes
  it by default.
- `BSON::Decimal128` has no `<=>`, `to_str`, `from_bits` or `as_json`. A
  Decimal128 is read as a `BSON::Decimal128`, not a `BigDecimal`. A
  program that needs `BigDecimal` requires `"bigdecimal"` itself; then
  `BSON::Decimal128.new` and documents take one, and `to_big_decimal`
  returns one. NaN, the infinities and negative zero convert only on a
  Spinel whose `BigDecimal` has them.
- No `to_bson`, `from_bson`, `BSON::ByteBuffer` or extended JSON.
  Encode with `BSON.encode(hash)` and decode with `BSON.decode(bytes)` or
  `BSON::Reader.new(bytes, pos).document`.
- Any NaN is written as `000000000000f87f`, the bytes the gem writes for
  `Float::NAN`. The gem writes a NaN with another payload as it is.
- An Integer outside int64 raises `RangeError`, as in the gem. On Spinel
  one only gets there under `--int-overflow=promote`; by default the
  arithmetic that would make it raises first.
- `BSON::ObjectId` has no `from_time`, `to_bson` or `as_json`.
  `BSON::Document` reads Symbol keys through `[]`, `[]=`, `key?`, `fetch`,
  `delete` and `dig`, but doesn't convert nested Hashes on assignment, as
  the gem's does.

**Wire protocol**

- `OP_MSG` only. A reply with any other op code raises
  `Mongo::Error::UnsupportedMessageType`, as the gem does for one it
  doesn't know.
- No compression, and no checksum on requests. A reply's checksum is
  skipped, not checked.
- No exhaust cursors: a reply with `moreToCome` set raises
  `Mongo::Error::ProtocolError`, since nothing asks for one.
- `Mongo::Error::ProtocolError` is this driver's own class, for a reply
  that breaks the framing (a length too small for the header, a section
  past the end, an unknown section kind or required flag). The gem has no
  class for these. The connection is closed after one.

**Connection**

- One connection, no pool and no monitoring. A refused or timed-out
  connect, or a handshake that fails, raises
  `Mongo::Error::NoServerAvailable` at once, where the gem keeps trying
  for `server_selection_timeout` (30 seconds by default). The message
  names the address and the cause, not a server selector.
- After a network error, a read past `socket_timeout`, or a reply the
  driver can't trust, the connection is closed and later commands on it
  raise `Mongo::Error::SocketError`. Nothing is retried, since a write may
  have reached the server.
- `Mongo::Error::OperationFailure` and `BulkWriteError` carry the gem's
  message, built from the reply the same way, without two additions: the
  note on where it happened (`" (on 127.0.0.1:27017, ...)"`) and the
  server's `errInfo` details (`" -- {...}"`). `OperationFailure` has
  `code`, `code_name`, `server_message` and `document`, but no error
  labels, write concern accessors or retryability predicates.
- The handshake offers no compression and sends no `env` or
  `backpressure` fields. Its `platform` names the runtime and the Ruby
  version Spinel implements (`"Spinel (Ruby 4.0.7), x86_64-linux"`), not
  Spinel's own version, which a program can't read. Servers older than
  MongoDB 6.0 are refused with `Mongo::Error::UnsupportedFeatures`.

**Authentication**

- SCRAM-SHA-256 and SCRAM-SHA-1 only: no X.509, LDAP (`PLAIN`), Kerberos,
  AWS or MONGODB-CR. The mechanism is chosen as the gem chooses it, from
  the handshake's `saslSupportedMechs`, unless one is asked for.
- SCRAM-SHA-256 passwords must be printable ASCII. SASLprep leaves those
  unchanged, and anything else would need its Unicode tables, so other
  passwords raise `ArgumentError` before anything is sent. SCRAM-SHA-1
  takes any password, since MongoDB hashes it with MD5 first.
- No speculative authentication: the first step goes in its own
  `saslStart` rather than inside `hello`, which costs one round trip per
  connection. No credential cache: each login runs PBKDF2 again (about
  40 ms compiled at the server's default 15,000 rounds).
- `Mongo::Auth::Unauthorized` carries the gem's message without its last
  part, `", used server: 127.0.0.1:27017 (STANDALONE)"`, and has `code`
  but no error labels. A connection whose login fails is closed.
- The hashes are Spinel's bundled `digest` package, which binds the
  runtime's own crypto: a program that authenticates links no libssl.
  HMAC and PBKDF2 are Ruby over it.

**Client and collections**

- `Mongo::Client.new` takes a seed list of one or more servers, as a
  `mongodb://` or `mongodb+srv://` URI or as `["host:port", ...]`, with the
  options `database`, `user`, `password`, `auth_source`, `auth_mech`
  (`:scram256` or `:scram`), `app_name`, `connect_timeout`, `socket_timeout`,
  `direct_connection`, `replica_set`, and for TLS `ssl`, `ssl_ca_cert`,
  `ssl_verify`, `ssl_verify_certificate` and `ssl_verify_hostname`.
  Options given beside a URI override its own. The gem does the same,
  except that with `mongodb+srv://` some of the URI's win there, such as
  `tls=false` over `ssl: true`. `load_balanced: true` raises
  `ArgumentError`, and the gem's other options are ignored.
- A URI is read as the gem reads it, with the gem's `InvalidURI`
  messages. Of its options, `authSource`, `authMechanism`, `appName`,
  `connectTimeoutMS`, `socketTimeoutMS`, `directConnection`,
  `replicaSet`, `tls`, `ssl`, `tlsCAFile`, `tlsInsecure`,
  `tlsAllowInvalidCertificates`, `tlsAllowInvalidHostnames` and
  `loadBalanced` (which `Client.new` refuses) are read
  and the rest are skipped, without the gem's logged warning for ones it
  doesn't know. A UNIX socket path raises `ArgumentError`.
- A `mongodb+srv://` URI's servers come from DNS, looked up once, when
  the client is made: the SRV records, and `authSource` and `replicaSet`
  from the TXT record. TLS is on, so it needs `require "mongo/tls"`.
  `srvServiceName` and `srvMaxHosts` are read. The rules and errors are
  the gem's, except that a server's name must be a valid host name, and
  except when DNS gives no answer. The gem then reports no
  records, or goes on without the TXT record's options; here
  `NoSRVRecords` gives the reason, and a failed TXT lookup raises
  `InvalidTXTRecord`. The names are taken as complete, without the
  `search` domains in `/etc/resolv.conf`.
- The client picks its server when it first connects, and again after
  the connection breaks or the server says it is no longer the primary:
  the seeds in order, then the members earlier `hello` replies named. A
  standalone server or a replica set's writable primary is used, and a
  secondary's `hello` names the primary to try next. With
  `direct_connection` the one seed is used, whatever it is. There is no
  monitoring thread and no read preference: every command goes to that
  server.
- A command the primary refuses as not primary (codes 10107, 13435 and
  13436, which say it ran nothing) is sent once more to the primary
  selected again, so a write right after a step-down goes through, as the
  gem's retryable writes make it. After the other "not primary" codes
  (11602, 189 and 91) the connection is dropped and the error raised.
- The gem's checks on credentials are made before connecting, with its
  messages: a mechanism without a user or password, an empty user or
  `authSource`.
- One connection per client, opened on first use. Clients made with
  `use` share it, and threads share it a round trip at a time, under a
  `Mutex`; the gem gives each thread a connection from its pool. A
  connection the server has closed since its last reply (a restart, an
  idle timeout) is found before anything is sent on it and replaced, so
  the command goes through; the gem retries the command instead. A
  forked child opens its own connection on first use, leaving the
  parent's alone.
- `Database` has `command`, `[]` and `collection_names`. `Collection` has
  `find`, `insert_one`, `insert_many`, `update_one`, `update_many`,
  `replace_one`, `delete_one`, `delete_many`, `count_documents`,
  `estimated_document_count`, `distinct`, `drop` and `indexes`. The write
  methods
  take `upsert` and `ordered`, but no write concern, collation, hint,
  array filters or `bypass_document_validation`.
- `find` returns a `Collection::View` with `sort`, `limit`, `skip`,
  `projection`, `batch_size`, `each`, `first`, `to_a` and
  `count_documents`. It isn't `Enumerable`, so `map` and the rest go
  through `to_a`. `each` without a block doesn't return an enumerator.
- `indexes` returns a `Mongo::Index::View` with `create_one`,
  `create_many`, `drop_one`, `drop_all`, `each` and `to_a`, and takes
  `batch_size`. It has no `get` and isn't `Enumerable`. The index options
  are `unique`, `name`, `sparse`, `expire_after` (or
  `expire_after_seconds`) and `background`; any other raises
  `ArgumentError`, where the gem sends it. `create_many` takes one Array
  of specs, not a list of arguments, and no options for the command
  (`commit_quorum`, `comment`). An empty Array or a spec without a key
  raises `ArgumentError`.
- A cursor left before its end (a `break` or a raise in the block,
  `first`, or a `limit` reached) is closed with `killCursors` at once. The
  gem leaves it open on the server until Ruby collects the cursor object.
- `insert_many` measures every document before sending any, so one over
  `maxBsonObjectSize` raises `MaxBSONSize` with nothing inserted, where
  the gem inserts the batches before it. It fills each batch up to the
  server's limits, where the gem splits in halves, and an ordered
  `insert_many` stops after the first batch with a write error. Its
  `BulkWriteError` carries the gem's result Hash.
- `Database#command` returns a `Mongo::Operation::Result` with
  `documents`, `first` and `ok?`. Replies are decoded in full, so a reply
  that holds a type from the BSON list above raises
  `BSON::Error::UnsupportedType`.

**TLS**

- TLS needs `require "mongo/tls"` after `require "mongo"`. A client given
  `tls=true` (or `ssl: true`) without it raises `ArgumentError` naming
  the require.
- No client certificates: `tlsCertificateKeyFile` (`ssl_cert`) raises
  `ArgumentError`, and so `MONGODB-X509` can't be used either. No
  `tlsCertificateKeyFilePassword`, `tlsCRLFile` or OCSP checks.
- `tlsAllowInvalidHostnames` (`ssl_verify_hostname: false`) is read and
  changes nothing: the server's name is checked whenever its certificate
  is. The gem 2.26 does the same, since Ruby's openssl still checks the
  name in the handshake after the gem turns its own check off. Use
  `tlsAllowInvalidCertificates` to skip both.
- A refused handshake raises `NoServerAvailable` at once, with the
  reason, where the gem keeps trying for `server_selection_timeout`.

## Spinel notes

Spinel behaviors the code works around, with the issue where there is one.

- `Float::NAN` and `0.0 / 0.0` pack with the sign bit set on Spinel
  (`000000000000f8ff`), where CRuby packs `000000000000f87f`. The encoder
  writes CRuby's bytes for every NaN, so documents match the gem's on
  both runtimes.
- Building a String with `s = s + piece` copies it every time and is
  quadratic on Spinel (2.5 s for 1 MB in 100-byte pieces), so the encoder
  appends with `<<`.
- A method whose last expression is `buf << x` returns the buffer, and
  once a program does that, Spinel copies the buffer on every later
  append: 40,000 appends of 100 bytes took 22 s instead of 41 ms. The
  encoder keeps its buffer in an ivar and every method that appends ends
  in `nil`. Encoding a 1.2 MB document takes about 50 ms compiled.
- `is_a?` doesn't narrow a `rescue` variable: after
  `rescue Mongo::Error => e`, `e.code` inside `if e.is_a?(Mongo::Error::OperationFailure)`
  raises `NoMethodError` compiled. Rescue the subclass itself, or pass
  `e` to a method and narrow there.
- An Array that gets an ObjectId pushed in one branch and a value read
  from a Hash in another takes ObjectId as its element type, and the
  other values read back as `nil` compiled. `insert_many` chooses each
  `_id` in one method (`Collection.id_or_new`) so its Array keeps them
  all.
- Threads run in parallel, with no global lock, so state that threads
  share needs a `Mutex` even for one read and one write. The ObjectId
  counter has one; without it, eight threads drawing ids at once repeated
  about 4% of them.
- `UDPSocket#send` raises `NoMethodError` once any class in the program
  defines a method named `send`, on Spinel d51d9c8d and f70fa4ba. The pinned
  7181da6 and master at 0e75e9b9 don't do this. The DNS lookup sends with
  `write`, which works on all four. The pinned Spinel has no `sendmsg`, and
  its `syswrite` can end a String at its first NUL:

  ```ruby
  list = [1, "x\0y".b]
  s = list[1]
  s << "z"
  STDOUT.syswrite(s) # 1 byte, not 4
  ```

- A class method named `merge` that takes two arguments is called with
  one once compiled, and raises `ArgumentError`. The client's method that
  lays a URI's options under the program's is named `layer`.
- A block parameter that `Thread.new` passes (`Thread.new(n) { |n| ... }`),
  put in a Hash literal that goes to a method, is refused at compile
  time. A value captured from an enclosing block works, as in
  `[0, 1].each { |n| Thread.new { coll.insert_one({ "n" => n }) } }`.
- A program that requires `"date"` and has a class method named `attr` that
  takes two arguments is refused at compile time (Spinel f70fa4ba):
  `date/datetime.rb:170: nil written into a non-nullable Integer slot: a
  Rational's numerator`. `Scram.message_field` was named that until v0.3.0.
  This compiles once `attr` has another name:

  ```ruby
  require "date"

  class Fields
    def self.attr(text, name)
      text.index(name)
    end

    def of(text)
      Fields.attr(text, "v")
    end
  end

  puts Fields.new.of("rv")
  puts Date.new(2026, 2, 1).year
  ```

  `examples/mongoid_store.rb` was written before the rename and keeps its
  `Date` field as a `Time`.
- Two uses of a String that a block hands back are refused by the pinned
  Spinel (7181da6) in a program with this driver, and compile on f70fa4ba.
  Keeping what a `yield` returns ("the String a yield's value hands on as a
  variable's write is shared with another name", matz/spinel issue 9258):

  ```ruby
  require "mongo"

  def step
    read = yield
    puts read
  end
  step { "" }
  ```

  And ending a block with an assignment to a String attribute ("an attribute
  assignment in value position"):

  ```ruby
  require "mongo"

  class Item
    attr_reader :name

    def initialize
      @name = nil
      yield self if block_given?
    end

    def name=(value)
      @name = value
    end
  end

  item = Item.new { |i| i.name = "Zinc" }
  puts item.name
  ```

  `examples/mongoid_store.rb` writes `"#{yield}"` for the first and ends
  the block with `nil` for the second.

## License

MIT. See [LICENSE](LICENSE).

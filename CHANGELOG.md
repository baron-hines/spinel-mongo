# Changelog

All notable changes to this package. Versions follow
[Semantic Versioning](https://semver.org/); `spin.toml`'s version moves
in the same pull request as the change.

## 0.3.2

- A program that has a class with a method named `send`, such as a web
  socket's, can connect with a `mongodb+srv://` string on Spinel d51d9c8d and
  f70fa4ba. The DNS lookup raised `NoMethodError` there. The query now goes
  out with `write` instead of `UDPSocket#send`.

## 0.3.1

- Encoding a String, Symbol or key that isn't valid UTF-8 raises
  `EncodingError`, as in the gem. The bytes were written, the server stored
  them, and the document couldn't be read back.
- Two differences from the gem remain. A binary String whose bytes are valid
  UTF-8 is written, where the gem refuses it as a value. A String in another
  encoding, such as ISO-8859-1, isn't converted: it raises unless its bytes
  are valid UTF-8.

## 0.3.0

Every command Mongoid sends for documents and indexes, Decimal128, and
`mongodb+srv://` strings. `mongodb+srv://` hasn't been tried against
MongoDB Atlas yet.

- A program that requires both `"date"` and this driver compiles on
  Spinel f70fa4ba. The method whose name kept it from doing so, internal
  to `Mongo::Scram`, has another one.
- `examples/mongoid_store.rb`, the code Roundhouse will generate for a
  Mongoid model, and `examples/mongoid_store_diff.rb`, which compares its
  commands and documents with Mongoid's for 100 of the census's 156 steps that
  touch shipments or send nothing.
- The census has 11 more steps, `later_*`: fields changed back, removed and
  assigned, and a stored document without its defaults.
- `sig/mongo.rbs`, types for the driver methods those examples call,
  checked by `test/sig_test.rb` and `examples/run.sh`.
- `mongodb+srv://` strings, with the gem's rules and errors: servers from
  SRV records, `authSource` and `replicaSet` from the TXT record, TLS on by
  default, `srvServiceName` and `srvMaxHosts`. A DNS lookup that fails
  raises with the reason. The two `srv` options now raise `InvalidURI` on a
  `mongodb://` string, as in the gem.
- `loadBalanced=true` in a URI, or `load_balanced: true`, now raises
  `ArgumentError`. It was ignored, and this driver has no such mode.
  `srv_max_hosts` and `srv_service_name` given to `Client.new` without a
  `mongodb+srv://` string raise `ArgumentError` too, as in the gem.
- `BSON::Decimal128`, written and read as the bson gem writes it, from a
  String or a `BigDecimal`. Documents take a `BigDecimal` too. Programs
  that don't require `bigdecimal` aren't linked with it. The whole
  Mongoid census now replays.
- A dev container, `.devcontainer/`, with what CI installs.
- `Collection#indexes`, a `Mongo::Index::View` with the gem's
  `create_one`, `create_many`, `drop_one`, `drop_all`, `each` and `to_a`.
  Indexes take `unique`, `name`, `sparse`, `expire_after` and
  `background`. For the indexes in the Mongoid census the commands are
  Mongoid's, byte for byte.
- A census of the commands Mongoid 9.1.1 sends, `test/mongoid/census.txt`,
  recorded by `oracle/mongoid_census.rb` and replayed by
  `test/mongoid_census_live_test.rb` through this driver and through the
  gem. `test/mongoid/README.md` says what the driver has for each command,
  option, operator and type, and what comes later.

## 0.2.0

TLS and seed lists of several hosts, so a client reaches a replica set's
primary.

- TLS, behind `require "mongo/tls"`: `Mongo::TLSTransport` over Spinel's
  `openssl` package, with `connect_timeout` bounding the handshake and
  `socket_timeout` each read, and `Mongo::TLSConnector` with the gem's
  `ssl`, `ssl_ca_cert`, `ssl_verify`, `ssl_verify_certificate` and
  `ssl_verify_hostname` options, and the URI's `tls`, `tlsCAFile`,
  `tlsInsecure`, `tlsAllowInvalidCertificates` and
  `tlsAllowInvalidHostnames`.
- Seed lists of several hosts: `Mongo::Server` selects a standalone
  server or a replica set's primary, follows a secondary's `primary`
  field, honors `direct_connection` and `replica_set` (`replicaSet`), and
  selects again after a "not primary" reply, sending the command once
  more when the server ran nothing.
- `BSON::Timestamp`, decoded and encoded as the bson gem does.

## 0.1.0

The first release: one server, as a URI or `["host:port"]`.


- The package skeleton: `spin.toml`, `Mongo::VERSION`, one dual-runtime
  test, and CI.
- The oracle harness, `oracle/run.sh`, with its first flow (`crud_live`).
- BSON: `BSON.encode` and `BSON.decode` for double, string, document,
  array, binary, ObjectId, boolean, UTC datetime, null, int32 and int64,
  byte-identical to the bson gem; `BSON::ObjectId`, `BSON::Int64`,
  `BSON::Binary`, `BSON::Document` and the gem's error classes.
- The wire layer: `Mongo::Wire.op_msg`, byte-identical to the gem's
  `OP_MSG` requests, and `Mongo::Wire::Parser`, which cuts replies out of
  a byte stream. `Mongo::Error` with `MaxMessageSize`,
  `UnsupportedMessageType` and `ProtocolError`.
- The connection: `Mongo::Transport` over Spinel's sockets with
  `connect_timeout` and `socket_timeout`, and `Mongo::Connection` with the
  `hello` handshake, `command`, `command_seq` and `write_seq`. The gem's
  `OperationFailure`, `BulkWriteError`, `NoServerAvailable`, `SocketError`,
  `SocketTimeoutError`, `UnexpectedResponse` and `UnsupportedFeatures`,
  with the gem's messages for failed replies.
- SCRAM-SHA-256 and SCRAM-SHA-1: `Mongo::Scram` over the bundled `digest`
  and `securerandom` packages, and `Connection#authenticate`, which picks
  the mechanism as the gem does. The gem's `Mongo::Auth::Unauthorized`,
  `InvalidNonce`, `InvalidSignature`, `InsufficientIterationCount`,
  `MissingScramServerSignature` and `InvalidServerAuthResponse`.
- The client and collection API: `Mongo::Client.new(["host:port"],
  options)` with `[]`, `database`, `use` and `close`; `Database#command`,
  `#[]` and `#collection_names`; `Collection#find`, `insert_one`,
  `insert_many` (batched by the server's limits), `update_one`,
  `update_many`, `replace_one`, `delete_one`, `delete_many`,
  `count_documents`, `estimated_document_count`, `distinct` and `drop`;
  `Collection::View` with `sort`, `limit`, `skip`, `projection`,
  `batch_size`, `each`, `first`, `to_a` and `count_documents`, over
  cursors that send `getMore` and close themselves with `killCursors`.
  The gem's result classes and `Mongo::Error::MaxBSONSize`.
- Connection strings: `Mongo::URI`, which reads `mongodb://` URIs as the
  gem does, and `Mongo::Client.new(uri, options)`, with the gem's
  `Mongo::Error::InvalidURI` and its checks on credentials.
- Threads and forks: threads share a client's connection a round trip at
  a time, a forked child opens its own, and a connection the server has
  closed since its last reply is replaced before it is used.
- Examples: `examples/quickstart.rb` and `examples/threads.rb`, which
  `examples/run.sh` compiles and runs in CI, checking each against the
  gem's output for the same program.

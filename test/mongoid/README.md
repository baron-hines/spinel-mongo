# The Mongoid census

`census.txt` holds every command Mongoid 9.1.1 sends, through the `mongo`
gem 2.26.0 to MongoDB 8.0.34, for the constructs Roundhouse will support:
documents, queries, relations and indexes. Tests that need to know what
Mongoid sends read it here instead of guessing.

`oracle/mongoid_census.rb` records it from a one-node replica set.
ObjectIds and the clock are scripted, so each run writes the same bytes,
and `oracle/run.sh` fails when a new recording differs from this file or
when the tables below don't list what is in it.
`test/mongoid_census_live_test.rb` replays it on the compiled driver and
`oracle/mongoid_census_live.rb` through the gem; both check that decoding
and encoding a command gives Mongoid's bytes, and print the same replies.

## Format

One line per command, in the order sent, three fields split by a space:

```
<step> <command name> <the command as a BSON document, in hex>
```

- A step that sends several commands has several lines, and a step that
  sends nothing (an update with nothing changed) has one: `<step> - -`.
- `lsid`, `$clusterTime`, `txnNumber` and `$db` are left out.
- `getMore`'s cursor id is written as int64 1, since the server picks it.
  A replay puts in the id its own server returned.
- Later phases read this file, so its format doesn't change.

## Steps

| Steps | Cover | For |
|---|---|---|
| `create_indexes_*`, `remove_indexes` | The `index` macro: unique, compound and sparse with a name, expiring, `background`; a unique index over duplicates | Phases 13, 50 |
| `train_*`, `create_*` | `create`, `new` and `save`, each field type, defaults, `as:`, timestamps, int32 and int64, invalid documents, a duplicate key | Phases 17, 24, 27, 30 |
| `update_*`, `reload`, `save_*`, `remove_attribute`, `destroy`, `delete` | Changed fields only, a field blanked, nothing changed | Phases 17, 28 |
| `all*` to `destroy_all_filtered` | The finders, `where` and each operator in both spellings, order, skip, limit, `first`, `last`, `count`, `exists?`, `pluck`, `distinct` | Phases 31 to 33 |
| `embedded_*`, `nested_*`, `embeds_one_*` | Each change to an embedded child, alone and with the parent, and nested attributes on embedded and referenced relations | Phases 45 to 47 |
| `belongs_to_*`, `has_many_*`, `has_one_*`, `includes_*`, `uniqueness_*` | Loading and assigning relations, eager loading, the uniqueness query | Phases 41, 42, 44 |
| `dependent_*` | Each `dependent:` option, with children and without | Phase 43 |
| `decimal_*` | A `BigDecimal` field | Phase 14 |
| `delete_all`, `drop_*` | Clearing a test's database | Phase 27 |
| `later_*` | Added last, so the lines before stay the same: a field assigned after `new`, changed back, removed and assigned, and a stored document without its defaults | Phases 17, 24, 28 |

## Where Mongoid differs from the plan

The plan's pages said otherwise on these. Mongoid's behavior is the one
to follow.

- **Insert order.** What `create` or `new` was given goes in the order it
  was given, then the defaults of the other fields, then `updated_at` and
  `created_at`; not in the order they are declared
  (`create_out_of_order`). Shipment's defaults are a lambda and `false`:
  one with any other fixed value goes before what `new` was given, which no
  step here shows. A field assigned after `new` goes after the defaults
  (`later_assign_after_new`). Phases 17, 22 and 24.
- **Missing fields.** A field that was never assigned is left out of the
  insert. One assigned nil, or a blank that casts to nil, is written as
  null (`create_defaults`, `create_explicit_nil`, `create_from_form`).
  Phases 17 and 24.
- **Changed fields.** A field given its stored value back isn't sent
  (`later_changed_back`). One removed and then assigned goes in `$set`
  alone, and one assigned and then removed in `$unset` alone
  (`later_remove_then_assign`, `later_assign_then_remove`). Phases 17
  and 28.
- **Defaults of a stored document.** A field missing from a loaded document
  gets its default, and the next update sends it
  (`later_insert_what_was_loaded`, `later_update_what_was_loaded`).
  Phases 17, 24 and 28.
- **`restrict_with_error` and `restrict_with_exception`** look for one
  child with a `find` of `limit` 1 and a projection of `_id`, not a count
  (`dependent_restrict_*`). Phase 43.
- **`background`** is sent in every `createIndexes`, false unless the
  index asks for it (`create_indexes_*`). Phase 13.

## Commands

"Yes" means the driver has a method that sends it. Every command here can
also be sent with `Database#command`.

| Command | Driver |
|---|---|
| `insert` | Yes: `insert_one`, `insert_many` |
| `find` | Yes: `find`. For Mongoid's `first`, use `limit(1)`: the driver's `first` alone sends no limit |
| `getMore` | Yes: sent by the cursor |
| `update` | Yes: `update_one`, `update_many` |
| `delete` | Yes: `delete_one`, `delete_many` |
| `aggregate` | Yes, for counting: `count_documents` sends this pipeline |
| `distinct` | Yes: `distinct` |
| `drop` | Yes: `Collection#drop` |
| `createIndexes` | Yes: `indexes.create_one`, `indexes.create_many` |
| `listIndexes` | Yes: `indexes.each`, `indexes.to_a` |
| `dropIndexes` | Yes: `indexes.drop_one`, `indexes.drop_all`. Mongoid names the index by its keys, not its name |
| `dropDatabase` | No `Database#drop`, and no driver phase adds one. Phase 27, which needs it, can send it with `Database#command` |

## Options

Fields of a command, and of the entries in its `updates`, `deletes` and
`indexes`.

| Option | Driver |
|---|---|
| `insert.ordered` | Yes |
| `insert.documents` | Yes |
| `find.filter` | Yes |
| `find.sort` | Yes |
| `find.limit` | Yes |
| `find.skip` | Yes |
| `find.projection` | Yes |
| `find.batchSize` | Yes |
| `getMore.collection` | Yes |
| `getMore.batchSize` | Yes |
| `update.ordered` | Yes |
| `update.updates` | Yes |
| `updates.q` | Yes |
| `updates.u` | Yes |
| `updates.multi` | Yes: `update_many` |
| `delete.ordered` | Yes |
| `delete.deletes` | Yes |
| `deletes.q` | Yes |
| `deletes.limit` | Yes: 1 from `delete_one`, 0 from `delete_many` |
| `aggregate.pipeline` | Yes, for counting |
| `aggregate.cursor` | Yes, for counting |
| `distinct.key` | Yes |
| `distinct.query` | Yes |
| `createIndexes.indexes` | Yes |
| `indexes.key` | Yes |
| `indexes.name` | Yes |
| `indexes.unique` | Yes |
| `indexes.sparse` | Yes |
| `indexes.expireAfterSeconds` | Yes: `expire_after` |
| `indexes.background` | Yes |
| `listIndexes.cursor` | Yes |
| `dropIndexes.index` | Yes |

## Operators

The driver sends operators as the program gives them, so it has them all.

| Operator | Used for |
|---|---|
| `$gt` | Queries |
| `$gte` | Queries |
| `$lt` | Queries |
| `$lte` | Queries |
| `$ne` | Queries, and uniqueness checks on a saved document |
| `$in` | Queries, `find` with several ids, `includes`, and `$pull` of nested children |
| `$nin` | Queries |
| `$match` | `count` |
| `$group` | `count` |
| `$sum` | `count` |
| `$set` | Changed fields, null for a blanked one, and an embedded list replaced whole |
| `$unset` | `remove_attribute`, a cleared embedded list, a removed `embeds_one` |
| `$push` | New embedded children |
| `$each` | Several children, or any saved with their parent |
| `$pull` | Removed embedded children, by `_id` |
| `$pullAll` | `delete_all` on a filtered embedded list |
| `.$.` | The positional path, when a child is saved alone. Saved with its parent, a child's path has its index |

## BSON types

| Type | Driver |
|---|---|
| `double` | Yes |
| `string` | Yes |
| `document` | Yes |
| `array` | Yes |
| `ObjectId` | Yes |
| `boolean` | Yes |
| `UTC datetime` | Yes. `Time`, `DateTime` and `Date` fields all use it |
| `null` | Yes |
| `int32` | Yes |
| `int64` | Yes |
| `Decimal128` | Yes: `BSON::Decimal128`, or a `BigDecimal` |

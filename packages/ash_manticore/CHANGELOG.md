# Changelog

## Unreleased

- `abs/1` and `geodist/4` expressions, Manticore's `ABS()` and `GEODIST()` in kilometres from
  degrees.
- A bulk upsert with `upsert_fields :replace_all` is no longer refused: Ash lists the primary key
  among the fields it replaces.

## 0.1.0

- `AshManticore.DataLayer`: Ash resources stored in Manticore real-time tables. Reads filter,
  sort by expression calculations, limit and offset; create, upsert (`REPLACE`), bulk create,
  update and destroy write.
- `AshManticore.Adapter`: an Ecto adapter rendering SphinxQL over MyXQL's text protocol.
- `exp/1` and `rand/0` expressions; `if/2`, `has/2` and `intersects/2` map to SphinxQL's `IF()`
  and `IN()`.
- `AshManticore.DataLayer.create_table/1` and `drop_table/1`.

# Changelog

## 0.1.0

- `AshManticore.DataLayer`: Ash resources stored in Manticore real-time tables. Reads filter,
  sort by expression calculations, limit and offset; create, upsert (`REPLACE`), bulk create,
  update and destroy write.
- `AshManticore.Adapter`: an Ecto adapter rendering SphinxQL over MyXQL's text protocol.
- `abs/1`, `exp/1`, `geodist/4` and `rand/0` expressions; `if/2`, `has/2` and `intersects/2` map
  to SphinxQL's `IF()` and `IN()`.
- `AshManticore.DataLayer.create_table/1` and `drop_table/1`.

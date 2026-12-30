# Database or schema name

Record the engine, owner, revision or date, and source of the model (migrations,
DDL or a live database). A code model alone cannot confirm the deployed schema.

| Domain | Tables and views | Key relationships | Source mappings and migrations |
| --- | --- | --- | --- |

Keep schema exports with the generated artifacts. If this application accesses
a database that another application owns, declare the dependency in
`docs/architecture/model.c4`.

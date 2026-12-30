# 0001 — Local tools and an optional documentation portal

- **Date** 2026-12-16
- **Status** Local tools accepted. Portal choice still open.

## Context

Developers need to navigate independently versioned applications and give
coding assistants focused excerpts from the code. DocFX/MSBuild, Compodoc and
Doxygen extract code information. LikeC4 describes the declared architecture.
APM distributes skills. All of these tools work without a portal or hosted
service.

## Options

| Option | Capabilities | Implications for the team |
| --- | --- | --- |
| LikeC4 | System views, components and declared relationships | Selected for architecture. Each application maintains its own model. |
| Backstage | Software catalog, ownership, search, TechDocs and GitLab integrations | A good fit if the team can operate a portal and manage hosting, identity, storage and upgrades. |
| EventCatalog | Catalog of domains, services, events and contracts with OpenAPI and AsyncAPI imports | Useful for distributed contracts. Adopting it requires an explicit licensing decision. |

## Decision and consequences

Use LikeC4 for architecture and keep contracts in the producer repositories.
Defer the portal decision.

Backstage uses the Apache-2.0 license. Its catalog reads YAML descriptors stored
alongside the code. TechDocs publishes Markdown documentation. Class extraction
for C# and C++ remains the responsibility of the local tools. The
[Backstage templates](../../integrations/backstage/README.md) provide a starting
point without deploying a server.

If the team adopts Backstage, use its descriptor as the source of ownership
information. Derive dependencies and architecture views from LikeC4. The
template omits a second, manually maintained `dependsOn` list.

EventCatalog v5 uses BSL 1.1, which sets conditions on free production use.
The team therefore excluded it from the baseline of tools that are free to use
without those conditions. If the team later adopts EventCatalog, identify the
authoritative source for each relationship before integrating it. Generate any
additional views from those sources to avoid duplicating LikeC4 declarations
by hand.

## References

- [Backstage software catalog](https://backstage.io/docs/features/software-catalog/)
- [TechDocs](https://backstage.io/docs/features/techdocs/)
- [GitLab discovery](https://backstage.io/docs/integrations/gitlab/discovery/)
- [Backstage license](https://github.com/backstage/backstage/blob/master/LICENSE)
- [EventCatalog licensing](https://www.eventcatalog.dev/license-faq)
- [EventCatalog OpenAPI support](https://www.eventcatalog.dev/docs/plugins/openapi/features)

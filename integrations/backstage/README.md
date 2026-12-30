# Optional Backstage integration

If the team adopts Backstage, prepare each application repository as follows.

1. Copy [catalog-info.template.yaml](catalog-info.template.yaml) to
   `catalog-info.yaml` at the application root. Set the name, type, lifecycle
   and owner. Replace `group:default/team-name` with a group from your catalog.
2. Copy [mkdocs.template.yml](mkdocs.template.yml) to `mkdocs.yml` at the
   application root and adjust the navigation.
3. Configure discovery for your Git host and TechDocs generation in the portal
   or its CI. The templates leave servers and accounts unconfigured.

Keep DocFX, Compodoc and Doxygen exports as artifacts or link to their published
sites. This TechDocs configuration does not convert their native formats.

The templates omit manually maintained dependencies. To display LikeC4
relationships in Backstage, the team would need to implement an exporter or
ingestion process that reads the validated model.

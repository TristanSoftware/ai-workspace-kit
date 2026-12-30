# Store location

Keep the store beside the applications in `planning/`. This lets the workspace
version plans with Git while applications retain their own planning conventions.
The launcher scopes registration to the checkout and selects the store by ID.

Teams pull workspace changes explicitly and link the relevant revision from
application PRs. They can turn the launcher off while retaining the Markdown.

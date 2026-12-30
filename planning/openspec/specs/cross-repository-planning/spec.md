# cross-repository-planning Specification

## Purpose

Give teams one place to review shared behavior while keeping application work
independent of the planning tool.

## Requirements

### Requirement: Optional participation

The workspace SHALL support ordinary application work without OpenSpec.

#### Scenario: A contributor has no CLI

- **WHEN** a contributor sets up an application or queries existing context
- **THEN** the workspace runs the requested operation without installing or invoking OpenSpec

#### Scenario: A team disables planning

- **WHEN** the team removes the OpenSpec setting or sets `enabled` to `false`
- **THEN** the launcher refuses planning commands and preserves the existing plans

### Requirement: Workspace isolation

Explicit planning commands SHALL target only the configured workspace store.

#### Scenario: Two application teams share a change

- **WHEN** a developer creates a change from one application and lists changes from another in the same workspace
- **THEN** both commands use the same plan under `planning/`
- **AND** neither application checkout changes

#### Scenario: The checkout belongs to another store

- **WHEN** the configured ID and the checked-in store identity differ
- **THEN** the launcher stops before writing any change

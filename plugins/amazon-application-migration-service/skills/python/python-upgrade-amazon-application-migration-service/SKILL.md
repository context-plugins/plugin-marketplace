---
name: "python-upgrade-amazon-application-migration-service"
description: "Upgrading existing Python code to a new version of the Amazon Application Migration Service Python SDK — a package version bump on code that already calls Amazon Application Migration Service. Load it before editing any file for the upgrade; it sets the upgrade workflow, the companion skill to load for each kind of change, and how to find the changes that still type-check. Python only; never load it for another language."
---

# Amazon Application Migration Service Python SDK — Upgrading to a new SDK version

An upgrade skips the plan-first flow in `python-integrate-amazon-application-migration-service` (no `amazon-application-migration-service-planner`, no `amazon-application-migration-service-plan.md`). Work through these steps in order.

## 1. Find every change your code meets

The type checker (`mypy`/`pyright`) shows only the members whose type changed or that were removed; where no checker runs, those surface at runtime as an `AttributeError`, a `TypeError` or a pydantic `ValidationError`. Other changes pass every check and still break the code: a default changed, an enum value added or dropped (the `{Enum}OrStr` alias still accepts the old literal), a wire alias (`Field(alias=...)`) changed. This SDK's models carry no length, range or pattern limits, so a limit the API added or tightened never shows in the diff; the provider refuses the request at runtime.

- Get both versions: the SDK source at both tags, or both published distributions (a wheel is a zip of the source). Listing members from them is inspection.
- Print every changed line of every model in one command, and read all of it:

  ```
  git diff -U0 <old-tag> <new-tag> -- amazon_application_migration_service/models | grep -E '^[+-]'
  ```

  Docstrings stay in: a field's docstring follows the field, and a multi-line one cannot be filtered by pattern, so read past them. Do not choose which models to read by the size of their diff: a one-line alias or default change breaks code as surely as a removed member. A `Field(...)` applies to the member it is assigned to, on the same line.
- Start from your code. Before editing, write a table with one row for every SDK member it sets or reads and one for every value it builds itself (keys, ids, references, joined strings): the member, its type, alias and default in the old and new versions, and, for a value the code builds, the longest value the code can produce. Fill every row. Where a value has no limit you can read in the SDK, write `UNVERIFIED` in its limit cell.

## 2. Load the companion for each kind of change

Before editing, load the companion for each kind of change the new version brings:

| Change | Load |
| --- | --- |
| models, enums or a field whose type changed | `python-models` |
| operations or their parameters | `python-calling-endpoints` |
| environments, retries, timeouts or logging | `python-configuration-resilience` |
| client setup | `python-client-initialization` |
| credentials | `python-authentication` |
| errors | `python-error-handling` |
| file uploads or binary responses | `python-file-handling` |
| event streams | `python-event-streams` |

## 3. Rewrite each use on the new version's terms

Write each use of a changed member the way its companion describes using it on the new version, as you would in a fresh integration. Code that type-checks only through a `cast`, `Any`, `# type: ignore`, `getattr`/`setattr`, `model_construct` (it skips validation), a dict of wire keys passed to `model_validate`, or a module under `amazon_application_migration_service/core/` is a defect.

Change only what the new version forces. Keep the signature of every function, class and type in your own code unless the new SDK makes the old one impossible; convert between your types and the SDK's where your code calls the SDK. Before changing a signature, search for every caller, tests included.

## 4. Decide what the new version cannot hold

The new version may be unable to hold something the old code produced: a value its type does not declare, no value for a member that became required, a value over a new or tighter limit. Decide what the code does in each such case and report the decision. Check each value your code builds against its limit for the longest input the code can produce, row by row from the table in step 1, and report every `UNVERIFIED` row.

## 5. Remove what the new version removed

When the new version removes a member and names nothing in its place, delete the code that set it, change any test that asserts it in the same way, and report the behaviour that is lost. A model keeps the fields it does not declare in `model_extra`; those are fields this SDK never modelled. A member the new version removed stays removed: never read it back out of `model_extra`.

## 6. Finish

Keep all other behaviour the same. In the summary, say how you compared the two versions, list each change you found that still type-checks and what you did about it, and report any behaviour the new version cannot keep. Claim a check only if you can name the command that made it.


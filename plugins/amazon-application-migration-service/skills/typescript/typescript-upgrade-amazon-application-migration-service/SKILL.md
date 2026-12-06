---
name: "typescript-upgrade-amazon-application-migration-service"
description: "Upgrading existing TypeScript or JavaScript code to a new version of the Amazon Application Migration Service TypeScript SDK (`amazon-application-migration-service`) — a package version bump on code that already calls Amazon Application Migration Service. Load it before editing any file for the upgrade; it sets the upgrade workflow, the companion skill to load for each kind of change, and how to find the changes that still compile. TypeScript/JavaScript only; never load it for another language."
---

# Amazon Application Migration Service TypeScript SDK — Upgrading to a new SDK version

An upgrade skips the plan-first flow in `typescript-integrate-amazon-application-migration-service` (no `amazon-application-migration-service-planner`, no `amazon-application-migration-service-plan.md`). Work through these steps in order.

## 1. Find every change your code meets

`tsc --noEmit` shows only the members whose type changed or that were removed. Other changes compile and still break the code: a value limit added or tightened on a schema (a `.check(…)` with `maxLength`, `minLength`, `pattern`, a numeric bound or `uniqueItems`), a `@default` changed, an enum value added or dropped (the open `(string & {})` tail still accepts the old literal), a wire name changed in a schema's `_keysMap`. No operation checks a limit: `{model}Schema.validate` does only when you call it, and otherwise the provider refuses the request at runtime (see `typescript-models`).

- Get both versions: the SDK source at both tags, or both published packages. Listing members from them is inspection.
- Print every changed line of every model, and read all of it. The first command drops TSDoc lines; the second puts back the one doc tag that matters, `@default`:

  ```
  git diff -U0 <old-tag> <new-tag> -- src/models | grep -E '^[+-]' | grep -vE '^[+-]\s*(/\*\*|\*)'
  git diff -U0 <old-tag> <new-tag> -- src/models | grep -E '^[+-]\s*\*.*@default'
  ```

  Do not choose which models to read by the size of their diff: a one-line limit or default change breaks code as surely as a removed member. A `.check(…)` applies to the property schema it is chained on, so read the two together.
- Start from your code. Before editing, write a table with one row for every SDK member it sets or reads and one for every value it builds itself (keys, ids, references, joined strings): the member, its type, limits and default in the old and new versions, and, for a value the code builds, the longest value the code can produce. Fill every row.

## 2. Load the companion for each kind of change

Before editing, load the companion for each kind of change the new version brings:

| Change | Load |
| --- | --- |
| models, enums or a field whose type changed | `typescript-models` |
| operations or their parameters | `typescript-calling-endpoints` |
| environments, retries, timeouts or logging | `typescript-configuration-resilience` |
| client setup | `typescript-client-initialization` |
| credentials | `typescript-authentication` |
| errors | `typescript-error-handling` |
| event streams | `typescript-event-streams` |

## 3. Rewrite each use on the new version's terms

Write each use of a changed member the way its companion describes using it on the new version, as you would in a fresh integration. Code that compiles only through an `as` cast, `any`, `@ts-ignore`/`@ts-expect-error`, a string literal where the enum member is gone, a hand-written `s.` schema, or a file under `src/core/` is a defect.

Change only what the new version forces. Keep the signature of every function, class and type in your own code unless the new SDK makes the old one impossible; convert between your types and the SDK's where your code calls the SDK. Before changing a signature, search for every caller, tests included.

## 4. Decide what the new version cannot hold

The new version may be unable to hold something the old code produced: a value its type does not declare, no value for a member that became required, a value over a new or tighter limit. Decide what the code does in each such case and report the decision. Check each value your code builds against its limit for the longest input the code can produce, row by row from the table in step 1.

## 5. Remove what the new version removed

When the new version removes a member and names nothing in its place, delete the code that set it, change any test that asserts it in the same way, and report the behaviour that is lost. A model's `additionalProperties` record carries fields this SDK never modelled; a member the new version removed stays removed: never read it back out of that record.

## 6. Finish

Keep all other behaviour the same. In the summary, say how you compared the two versions, list each change you found that still compiles and what you did about it, and report any behaviour the new version cannot keep. Claim a check only if you can name the command that made it.


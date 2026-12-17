---
name: "typescript-upgrade-amazon-application-migration-service"
description: "Upgrading existing TypeScript or JavaScript code to a new version of the Amazon Application Migration Service TypeScript SDK (`amazon-application-migration-service`) — a package version bump on code that already calls Amazon Application Migration Service. Load it before editing any file for the upgrade; it sets the upgrade workflow, the companion skill to load for each kind of change, and how to find the changes that still compile. TypeScript/JavaScript only; never load it for another language."
---

# Amazon Application Migration Service TypeScript SDK — Upgrading to a new SDK version

Do the steps in order. Do not use `typescript-integrate-amazon-application-migration-service`, `amazon-application-migration-service-planner` or `amazon-application-migration-service-plan.md` for an upgrade.

## Never

- Never change the package version before step 3 is done. After the bump, the compiler's errors take over and you stop looking for the changes that still compile.
- Never cut a file short with `head`, `tail`, `Select-Object -First`, `Select-String` or any filter. Read it in parts instead.
- Never run the script's steps yourself or write your own diff. Run the script.
- Never decide from memory which SDK types your code uses. The script decides.
- Never skip a file because it is short. A one-line limit or default change breaks code.
- Never take silence in a doc as a fact about the code. If the source shows a cursor, a limit or a flag, the source wins.

## 1. Run the diff script

Run this one line. Replace only the `<...>` parts. Use full paths everywhere.

```
git -c "alias.sdk-upgrade-diff=! bash '<skill-dir>/scripts/sdk-upgrade-diff.sh'" sdk-upgrade-diff --sdk https://github.com/context-plugins/amazon-application-migration-service-typescript-sdk --old <old-tag> --new <new-tag> --project <project> --project <tests> --out <out>
```

- `<skill-dir>`: the folder that holds this SKILL.md.
- `<old-tag>`: the tag of the version you upgrade from, the one your project installed.
- `<new-tag>`: the version you upgrade to.
- `<project>`: the folder of the code you upgrade. Add one more `--project` for each other folder that uses the SDK, including the tests folder.
- `<out>`: a new folder in the system temp directory, outside the project. Keep the same `<out>` every time you run the line again.

Rules for this line:

- Copy it as written. It works from PowerShell, cmd, bash and zsh.
- Do not replace it with plain `bash` (on Windows that can start WSL).
- Keep the space after `!`. Without it, an interactive bash or zsh reads `!bash` as a history expansion.
- Do not clone, download or unpack the SDK yourself. The script does it.
- If the script stops with an error, fix the one thing the error names (a tag, a path, the git version) and run the same line again.
- If you were given the SDK source as folders or archives (`.zip`, `.tar.gz`, `.tgz`), drop `--sdk` and pass `--old <old-source-path> --new <new-source-path>`. If there is one folder with an entry per version, pass it as `--sdk <folder>` and keep `--old <old-tag> --new <new-tag>`.

## 2. Read everything the script wrote

The script prints a summary. It lists five files under "Read":

1. `used-diff.txt` — code changes in the SDK files your code uses.
2. `removed-used.txt` — things your code uses that the new version removes.
3. `limits-used.txt` — value limits (`.check(…)`), defaults and wire keys (`_keysMap`) that changed.
4. `doc-diff.txt` — TSDoc that changed.
5. `enum-values.txt` — enum values added or dropped.

Read each of the five files to its last line, in parts if it is long.

Then do these checks:

- **2a. `used-files.txt`.** If your code uses an SDK file that is missing (for example through a helper), add its path on its own line, with a `# reason` line above it. Never delete a line. Run the step 1 line again with the same `<out>`: it keeps your lines and rebuilds every other file.
- **2b.** If `used-diff.txt` shows a member whose type file is not in `used-files.txt`, do 2a for it.
- **2c. `removed-used.txt`.** If an entry says a type was renamed or moved, run the compare command it gives.
- **2d. `limits-other.txt`.** For each file: if your code builds that object (also inside another request), do 2a for it. If not, write "not built" for it in the table in step 3.
- **2e.** Open `no-code-change.txt`, `added.txt` and `removed.txt`. You use `added.txt` and `removed.txt` again in step 7.

To see a declaration with its TSDoc at either version, run the `git -C <repository> show` line the summary prints, with the version and the file you want. The summary names the repository and the two versions the script compared. TSDoc explains defaults, filters, paging and what a removed member was for. Never filter it out.

## 3. Write the table

Write `<out>/step1-table.md` before any edit. Add one row for:

- every SDK member your code sets or reads, and
- every value your code builds itself (keys, ids, references, joined strings).

Use these columns:

```
| Member | Old: type, limits, default | New: type, limits, default | Longest value the code builds | What can now come back that could not before | Source file |
| --- | --- | --- | --- | --- | --- |
```

- Fill each row from `used-diff.txt`, `removed-used.txt`, `limits-used.txt` and `enum-values.txt`.
- "What can now come back" means: missing, `null`, an empty array, or a new enum value. Write "none" if nothing.
- Every cell must be filled. A table in your head does not count.

Now change the package version.

## 4. Load the companion skill for each kind of change

| The new version changes | Load |
| --- | --- |
| models, enums, types of fields or properties, how values are represented or accessed | `typescript-models` |
| operations or their parameters | `typescript-calling-endpoints` |
| environments, retries, timeouts or logging | `typescript-configuration-resilience` |
| client setup | `typescript-client-initialization` |
| credentials | `typescript-authentication` |
| errors | `typescript-error-handling` |
| event streams | `typescript-event-streams` |

## 5. Rewrite each use the new version's way

- Write each use of a changed member the way its companion skill says, as in a fresh integration.
- These are defects: an `as` cast, `any`, `@ts-ignore`/`@ts-expect-error`, a string literal where the enum member is gone, a hand-written `s.` schema, or any use of `src/core/` to make the code compile.
- Change only what the new version forces.
- Keep the signature of every function, class and type in your own code. Convert between your types and the SDK's types where you call the SDK.
- If the new SDK makes an old signature impossible, search for every caller (tests included) before you change it.

## 6. Check what you send and what comes back

### What you send

For each row of the table where your code builds a value:

- Compare the longest value the code can build with the new limit.
- Check that every member that became required gets a value.
- Check that every value fits the member's new type.

No operation checks a limit: `{model}Schema.validate` does only when you call it (see `typescript-models`). Otherwise the provider refuses the request at runtime.

If a value can break a rule, decide what the code does and report that decision.

### What comes back

For each row where something new can now come back, do all five:

1. **Example.** Write one response that has the new value: the member missing, the new enum value, the empty array.
2. **Trace.** Follow it through every place your code reads that member, to the final result (a total, a balance, a status, an allow or refuse).
3. **Judge the result.** Is the final result still correct? Not "does it still run". Watch `===`, `includes`, `Map` and object lookups, `switch` and `filter`. A missing value matches nothing, so the record silently drops out of a sum, count or check. If the result is still correct, change nothing and say so.
4. **Fix the meaning.** Read the member's TSDoc to learn what the API means by the new value. A record with a missing member still exists and still counts. Do not:
   - leave a comparison because it compiles,
   - filter out records without the value,
   - substitute `""`, a default or a placeholder,
   - throw where the old code returned an answer.

   Throw only if no correct answer exists, and report it.
5. **Test.** If the project has tests, add one that feeds in the example and checks the final result.

Example (invented names, to show the method):

```
Row:      LineItem.categoryId   was: string   now: string | undefined (can be missing)
Example:  a line item with no categoryId
Trace:    getFoodTotal -> items.filter(i => i.categoryId === foodId).reduce((t, i) => t + i.price, 0)
Result:   the item is skipped, so the total is too low. No error. WRONG.
Bad fix:  (i.categoryId ?? "") === foodId      (still skipped)
Bad fix:  .filter(i => i.categoryId != null)   (still skipped)
Good fix: read the TSDoc for when categoryId is left out; get the
          category another way so the item is still counted
Test:     feed in the item with no categoryId; assert the total includes it
```

## 7. Replace what the new version removed

For each entry in `removed-used.txt`, and anything else your code uses that is gone:

1. **Purpose.** Write what your code used it for, as the result the caller relies on. Not the SDK member's name.
2. **Search.** Look for what gives that result in the new version, in this order:
   - the entry in `removed-used.txt`: the old TSDoc or `@deprecated` tag often names the replacement, and it lists names the same file adds;
   - members the new version adds to models your code still uses (`used-diff.txt`);
   - every operation of the resource that lost it, and of resources that work on the same records, including new ones in `added.txt`. Read their TSDoc. Check `removed.txt` for what went with it.

   Keep the command you searched with.
3. **Replace.** If you find it, rewrite only the body of your function. The function, its signature, its callers and its tests stay. If several candidates fit, compare them. Prefer the one that gives the result in the same call and leaves the records in the same end state as before. A candidate that needs later calls to finish, or leaves pending what the old code completed, changes the function's behaviour. Report which you picked and why. Use a new member only to replace something removed.
4. **Nothing found.** Keep the function. Make it fail the same way your code already reports a provider failure. Report the lost behaviour and the search that found nothing. For a removed model member with no replacement, delete the code that sets it, and change a test only where it asserts that member.

These are defects:

- a function of your own that is deleted,
- a function left with an empty body,
- a function that returns success without calling the API.

A model's `additionalProperties` record does not bring back a removed member. Never read one back out of it.

## 8. Finish

Print every declaration and test your change removed. `<start>` is the commit you began from:

```
git diff -U0 <start> -- . | grep -vE '^(---|\+\+\+) ' | grep -E '^-\s*export\b|^-\s*(async\s+)?function\s|^-\s*(abstract\s+)?class\s|^-\s*(public|private|protected)\s|^-\s*(it|test|describe)(\.\w+)?\('
```

For each line, find what replaced it. If nothing did, or the signature changed, either restore it or name the SDK change that made it impossible.

If a new test assertion fails, find out why before you change the assertion.

Write the summary with these headings. Claim a check only if you can name the command that ran it.

```
## How I compared the versions
## Changes that still compile, and what I did about each
## Values that can now come back differently (example, result before, result after)
## Replacements for removed members (what replaced it, where I found it, why I picked it)
## Declarations or tests I removed, and why
## Behaviour the new version cannot keep
```


# Repository conventions (agents and developers)

## Parse numeric tool arguments with bounds

Integer values from tool arguments must go through range-aware parsing before they are passed to APIs sensitive to negative or out-of-range values.

- **Parsing entry points:** Use helpers such as `ToolArgumentNumber`, `toolInt(...)`, and `optionalInt(...)`. Do not cast with `as? Int` and use the result directly.
- **Sensitive APIs:** `suffix`, `prefix`, `reserveCapacity`, array/string subscripts, `Array(repeating:count:)`, `dropFirst`/`dropLast`, `Range` construction, `UInt32`/`UInt16`/`UInt8` conversion, and arithmetic such as `pageSize + 1` before passing the result to another API.
- **Validation:** Validate ranges at the entry point. Use `assert` in Debug to expose caller errors; in Release, clamp defensively with `max(1, min(limit, value))`. Do not silently turn invalid input into an empty result.
- **Keep schemas in sync:** A tool's `inputSchema` must declare the same `minimum` and `maximum` as its implementation.
- **Example:**
  - Incorrect: `items.suffix(limit)`
  - Correct: assert `limit` is in `1...200` at the entry point, then use `items.suffix(max(1, min(200, limit)))`.

Applies to every `SuperAgentTool` under `Packages/` and any directly called service entry point that may receive tool arguments.

## Throw tool failures

Do not represent tool failures as returned strings such as `"Error: ..."`, `"Failure: ..."`, or `"Missing ..."`. Strings returned from `SuperAgentTool.execute` are wrapped as successful results (`isError == false`), so the model cannot reliably recognize a failure.

- **Use:** `throw ToolExecutionError.executionFailed(toolName: name, reason: "...")`. `ToolExecutionManager` will mark the result as an error.
- **Pass errors through:** In a `catch` block, first use `catch let error as ToolExecutionError { throw error }` so an existing tool error is not wrapped as ordinary text.
- **Exceptions:** Localized `Error.errorDescription` / `failureReason` implementations may return strings. Genuine empty-result messages such as `"No projects found."` or `"No records."` may also be returned.
- **Gate:** `python3 Scripts/check-tool-failure-strings.py` scans tool source. It prints `file:line` and exits non-zero when it finds a returned failure literal. CI is configured in `.github/workflows/tool-failure-strings.yml`.

Applies to `execute` / `executeResult` implementations for all `SuperAgentTool` types under `Packages/`.

## Validate identity before asynchronous shared-state writes

Before a `Task` or `async` method writes ViewModel or shared service state after an `await`, confirm it still belongs to the current context (account, project, connection, session, selected item, and so on). Capturing a value once and assigning after an `await` can let an old request overwrite the context the user has since selected.

- **Pattern:** capture identity → await → compare before writing. Identity may be `accountID + folder`, `projectPath`, `configID`, `imageID`, `selectionGeneration`, or `logGeneration`. If the identity differs, return without writing state or an error message.
- **Check error paths too:** Compare identity before writing `errorMessage` in `catch`; an old request's failure must not overwrite the new context.
- **Paging:** Capture the list identity and count (or generation). Before writing, confirm the list is still from the same load; otherwise discard the page instead of appending it.
- **Loading state:** Do not use a single `isLoading` / `isSyncing` Boolean for both data writes and overlapping operations. Use a counter (`beginLoading()` / `endLoading()` with `defer`) or separate flags such as `isLoading` and `isLoadingMore` so an older task cannot stop a newer task's indicator.
- **Incorrect:**
  ```swift
  let configID = selectedConfig?.id
  let rows = try await fetchRows(configID)
  sqliteTables = rows // The database may have changed during await.
  ```
- **Correct:**
  ```swift
  let configID = selectedConfig?.id
  let rows = try await fetchRows(configID)
  guard selectedConfig?.id == configID else { return }
  sqliteTables = rows
  ```
- **Regression test:** For each fix, add at least one delayed/gated test where an old request finishes late and prove it cannot overwrite the newer state. Testing only the final success path is insufficient.

Applies to `Task` / `async` methods under `Packages/` that write `@Published`, `private(set) var`, or shared service state after an `await`.

## Validate a repository after moving it

Do not start work immediately after copying the repository to another disk or path. First confirm the copy is a usable Git repository; copying can omit objects or refs or leave the checkout on an old commit.

1. **Check that Git can read the repository.**
   - `git status` must work without `bad object HEAD` or `fatal: not a git repository`.
   - Confirm `git rev-parse HEAD`, `git cat-file -t <HEAD>`, and `git log -1` can read the current commit. If an object is missing, try `git fetch origin` first.
2. **Measure divergence from origin.**
   - Run `git fetch origin`, then `git rev-list --count HEAD..origin/<base-branch>` to measure how many commits behind the checkout is.
   - If the count differs from expectations (for example, a checkout with a recent commit appears dozens of commits behind), treat the copy as a stale snapshot, not a baseline.
   - Use `git remote -v` to confirm the remote points to the real repository, not an old path or local directory.
3. **Identify ownership of uncommitted changes before changing anything.**
   - Run `git status --short` and compare each changed file against the old checkout with `diff -q <new-copy-file> <old-copy-file>`.
   - If the content matches the old checkout's `HEAD`, the difference may only be a stale-snapshot artifact. If the new copy contains work absent from the old checkout, preserve it first with `git stash push -u -m "<date>-pre-sync"` before aligning.
   - Check old-checkout uncommitted changes separately. Confirm whether each change exists as a commit in the new copy's origin history before deciding how to handle it.
4. **Align safely.**
   - If the new copy has no unique local commits, prefer `git merge --ff-only origin/<base-branch>`. If uncommitted changes may conflict, preserve them first.
   - Never run `git reset --hard` or `git checkout -- .` before identifying and preserving uncommitted work.
5. **Confirm before building.** The working tree should be clean or contain only clearly unrelated changes, and `git rev-parse HEAD` should match `origin/<base-branch>`. On external volumes, slow builds may be caused by I/O or lock files; do not immediately assume a code defect.

## Concurrent commits from multiple sessions

Multiple sessions may commit in the same repository. The index is shared at repository level, so `git commit` can accidentally include another session's staged changes.

- **Inspect the staged set before committing:** Run `git diff --cached --name-only` and confirm it contains only files for this change. If another session's file is staged, unstage that specific path with `git restore --staged <path>`; do not include it.
- **Never stage everything:** Do not use `git commit -a`, `git add -A`, or `git add .`. Stage only explicit paths with `git add <path>`.
- **Check the working tree before committing:** Run `git status` and identify work in progress from other sessions. If present, state which files this commit includes so ownership is clear.
- **Fetch before pushing:** Run `git fetch` and push only your own intended commits. If the remote already contains your commit, do not push it again or rebase away another session's work just to push.

Applies to every session and automation that stages, commits, or pushes in this repository.

## English-only GitHub communication

All AI-authored GitHub-facing prose must be written in English. This includes issue and pull-request titles and descriptions, comments, reviews, commit messages, release notes, and summaries posted to GitHub. Do not write Chinese prose or quote Chinese text in GitHub communications; describe the relevant content in English and point to its file or line instead.

This rule applies to communication and documentation, not product localization data. Preserve Chinese translations in localization catalogs and source values where the app supports Chinese. When reporting those values on GitHub, explain them in English without pasting Chinese text.

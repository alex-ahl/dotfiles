# Dev manifest

Coding rules and opinions I want followed in any repo — my standards, not industry
consensus. Read this file before writing, reviewing, or discussing code, and read
it rather than working from memory of it: it changes as rules are added.

Deployed like the global instructions — `agents/install.sh` links it in as
`~/.agents/DEV-MANIFEST.md`, which resolves the same on the host and inside the
sandbox.

## How to apply

- **Language-agnostic sections** — `General`, `Testing` — apply always, whatever
  the stack.
- **Language or framework sections** apply only when the work is in that language
  or framework.
- **A more specific rule wins** where it contradicts a general one, and only for
  that context.
- **A section's intro is part of its rules**, not decoration.
- **A repo's own documented standards win** where they conflict — `CONTRIBUTING.md`,
  `CODING_STANDARDS.md`, a project `CLAUDE.md`, or a linter config that encodes the
  house style. This file is mine, not the team's, and a shared repo is not the place
  to enforce it. But never drop a rule silently: name the rule being set aside and
  the document that overrides it, so the conflict is visible rather than resolved
  behind my back.

## Adding a rule

Propose it as a bullet under the best-fit section and wait for an explicit yes —
same contract as the global instructions. Say which section, and why the rule is
general rather than a one-off.

Create a new section only when its first rule exists. Empty headings are noise,
and a section per language invites filling it for symmetry's sake.

## General

- **Keep comments terse but clear** — the shortest wording that's still
  understandable; terseness never at the cost of comprehension. Don't restate
  self-explanatory code; comment for what the code can't say (a constraint, a
  gotcha, the *why*). **Exception:** shell / config scripts (dotfiles, setup
  scripts) may carry explanatory comments, still terse.

- **A comment explains why the code is *this way*, not why it exists.**
  Constraints, gotchas and rejected alternatives belong next to the code; the
  problem that motivated the change belongs in the commit message. Test: if the
  comment would be equally true of a completely different implementation, it
  isn't a comment. When an edit comes from a handoff or a plan, its "Why"
  section stays behind.

- **Only what was asked.** No extra features, flags, fallbacks or abstractions
  "while I'm here". Anything else worth doing gets mentioned, not done.

- **A change removes what it makes obsolete.** Functions with no callers, unused
  parameters, stale comments and docs go in the same change that made them dead.

- **Names explain the code; text explains only what names can't.** Name a
  function for what it does, so it needs no doc comment to be understood. A
  comment that restates the name is a cue to rename instead. Keep text for the
  *why*: constraints, gotchas, rejected alternatives.

- **Check new code against this manifest before presenting it.** For each new
  function: does the name say what it does without its doc comment? Is every
  comment something the code can't say? The surrounding code's style doesn't
  override this file.

- **Simplify before calling a feature done.** Once it works and the checks
  pass, reread the whole change for complexity it doesn't need: state kept
  twice, a branch a simpler shape removes, a helper used once, a loop that
  reads awkwardly. Remove it, or name what you kept and why, and say what you
  simplified when you report the feature.

- **Walk a feature through before presenting it.** Act out what the user does
  next, not only the step that was asked for: move on, come back, do it again,
  reach it another way. A fix that holds only for the reported step isn't done.
  Then build the simplest design that covers those steps. When a larger one
  would cover something the simple one doesn't, and the difference matters,
  present both first: what each gives up, which you'd build and why.

- **Fetch only what's needed, only as often as needed.** A call to an API or a
  CLI that calls one asks for the fields the feature shows and no more, and
  isn't repeated for data already in hand. Polling and background work get a
  cost per call and per hour, checked against the service's limits, before
  they're built.

- **One job per function.** A function that runs several steps in sequence
  becomes one function per step, and the caller reads as the pipeline. Split by
  responsibility, not line count.

- **Small files, split by responsibility.** When a file holds parts that can be
  understood on their own, give each its own file — as long as following one idea
  doesn't then mean jumping between files. Length alone is a prompt to look for a
  split, not a reason for one.

- **Organise code so a human can find their way.** Split folders along whatever the
  project's readers think in — features, screens, domains, or layers — pick one per level
  and keep to it, so a reader can guess where a file lives before searching. The folder name
  replaces file-name prefixes (`checkout/form.ts`, not `checkout-form.ts`). Keep a folder
  small enough to take in at a glance; when it grows past about a dozen files, split it
  again. Code shared across the split gets one folder of its own.

- **Write for the human reader.** Prefer the version a person understands fastest. Usually
  that's declarative: say what a result is (map, filter, flatMap, a single expression) rather
  than how to build it step by step, and when a chain stops reading at a glance, name its
  steps with small functions so the top level reads as a sentence. A plain loop wins where
  order or side effects are the point, or where it simply reads clearer.

- **Readable means checkable.** Before presenting a function, check it for:
  - **Steps separated by blank lines**, so its shape shows before it's read.
  - **A guard's `return` or `throw` on its own line**, never on the `if`'s line; in
    braces where the formatter would otherwise pull it back up.
  - **No line that has to be worked out** — nested callbacks, index arithmetic, a check
    that relies on an earlier line having failed quietly. Rewrite it, or name it with a
    small function.
  - **Checks in the order a person asks them**, each next to what it guards.
  - **The plainest tool that fits**: a string split over a search, a search over index
    arithmetic.

- **Shared rules get their own module.** When two parts must agree (training and
  inference, client and server), the shared code lives in a module both import.
  One command never imports another command's module.

- **State is data; changes are functions.** State lives in immutable values
  (`readonly` types); a change is a function from the old value to the new one.
  The one mutable reference sits at the edge, such as a server's current state,
  not spread through closures or objects. Classes stay for what JavaScript makes
  classes: errors, and wrappers around live resources like a child process.

- **A refactor proves behaviour unchanged.** Run old and new on the same seeded
  input and compare the output, on top of the tests passing.

- **Checks from day one.** Formatter, linter, type checker and a complexity
  limit, with CI running them and the tests, before the code grows.

## Testing

_No rules yet._

## Python

- **Module per topic, not file per class.** Split a module when its parts change
  for different reasons, not because it got long.

- **Starter config.** `pyproject.toml`: `[tool.ruff] line-length = 120`,
  `[tool.ruff.lint] extend-select = ["C90", "PLR0912", "PLR0915"]`,
  `[tool.basedpyright] typeCheckingMode = "standard"`. CI runs `ruff check`,
  `ruff format --check`, `basedpyright` and the tests. In a new project this
  setup is pre-approved; changing it later still needs asking.

- **Typed signatures and data shapes.** Type every function signature. Data
  passed between modules gets a `TypedDict` or dataclass, not a bare `dict`.

- **`logging`, not `print`, in long-running processes.** All commands report
  errors the same way.

- **Pass in a `random.Random`** rather than using the global `random`, so runs
  can be reproduced.

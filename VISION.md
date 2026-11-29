# Vision

`nix-jointhefreeworld` is one flake carrying thirty-five packages: eighteen
programs, seven Guile libraries, five Emacs packages, and the five Guile
dependencies nixpkgs has no package for. Its direction is to be the smallest
possible amount of packaging that makes a set of independent repositories
installable together — a set that owns *pins* and never owns *build recipes* —
and then to close the three gaps that currently keep it from feeling like a real
package source: it is slow to install, it cannot be developed in, and its claim
that `nix flake check` verifies the set is true of the Emacs half only. The
ranked list below is that work ordered by what it buys, together with the holes
the same check cannot see at all.

## Where nix-jointhefreeworld is today

Three flakes, each with its own lock. The root `flake.nix` declares twenty-five
`flake = false` inputs — one per program or library, pinned either to a tag or to
a branch — and follows two halves: `guile-deps/` (the five nixpkgs branches) and
`emacs/` (the five elisp repositories). `inputs.nixpkgs.follows` keeps all three
on one nixpkgs, and `?dir=emacs` lets an Emacs configuration fetch five small
repositories and never the Guile side. Three systems: `x86_64-linux`,
`aarch64-linux`, `aarch64-darwin`. `x86_64-darwin` is absent on purpose, because
nixpkgs 26.11 dropped it and listing it would break evaluation for every
consumer. Each half carries a lock of its own, though, and those locks pin a
nixpkgs of their own — today one 28 days older than the set's — which is what a
`?dir=` consumer builds against and what `nix flake check ./emacs` tests.

The architecture is one idea applied three times: **the set says which commit to
take, and the project says how to build itself.** Every package is
`final.callPackage` over the expression in its own repository — `default.nix` or
`package.nix` — so this repository never restates a build, and the two cannot
drift. That is also why the attribute names are nixpkgs' own (`guile-veritas`,
`maak`), which lets `overlays.default` *replace* an older nixpkgs copy in place
rather than add a second one under a different name.

Four overlay outputs carry it: `overlays.default` puts every name into `pkgs`;
`overlays.namespaced` puts them under `pkgs.jointhefreeworld` and shadows nothing;
each name has a per-package overlay built against the whole set, so
`overlays.araneola` still finds this set's `guile-scriba`; and `emacsOverlay` is an
overlay for the *Emacs package scope* rather than for `pkgs`, applied with
`overrideScope`, because that is where an elisp package actually lives. `packages`
keeps every attribute lazy, so a project that breaks its own expression takes down
itself and nothing else; `checks` forces the set, and filters by each derivation's
`meta.availableOn` so a Wayland dock is left out on Darwin without a list of names.

`maak.scm` is the release tooling. `check-updates` reads `flake.lock` by handing a
`builtins.fromJSON` expression to `nix-instantiate`, then asks each repository what
it has now with one `git ls-remote` per pin — retried three times, because a check
that cries wolf on one lost packet is a check nobody trusts. Tags are compared the
way `sort -V` compares them, so `v0.9.10` follows `v0.9.9`. `update` rewrites a tag
in the flake that declares it, moves a branch with `nix flake update`, and relocks
from the halves up to the set. `nixpkgs` is reported separately and never moved,
since moving it is a decision about every package at once. The hold list is empty
today — the entry it carried was `emacs-maak`, released since — so the hold is
machinery with nothing in it; what the report does carry, without saying so, is
two elisp pins whose lock ref is `trunk` rather than a tag (`veritas-el`,
`welkomscherm-el`), each printed as a branch that has not moved, which is the same
line whether the tracking is deliberate or forgotten.

## The vision

1. **Installing a package is a download, not a compile.** There is no binary cache
   today, so every fresh install compiles Guile bytecode and every Emacs suite
   re-runs on the user's machine. A signed cache published from CI would make the
   set feel like a distribution instead of a build.
2. **The set can be developed in, not only installed from.** There is no
   `devShells` output and no `formatter`, so `nix develop` and `nix fmt` do not
   work in the repository that packages thirty-five projects. Both are outputs
   this flake should have had from the start.
3. **`nix flake check` means every suite of every project.** Today it builds the
   whole set and runs the five Emacs ERT suites, explicitly, from source. The
   Guile projects' own Veritas suites run only if their individual expressions run
   them — there is no `suites` table for the Guile half, and a green check
   therefore proves less than the README implies.
4. **The forks are a queue, not a dependency.** The five `guile-deps` entries let
   a package be installed before nixpkgs has it, and each is meant to disappear
   when its branch merges. The set should know which are still needed and say so,
   because a staging area nobody audits becomes a fork nobody maintains.
5. **One lock is the release, and it is verifiable.** A consumer pins a revision of
   `flake.lock` and gets a set known to build together — and the artefacts that
   lock produces should be addressable, so "known to build" is checked rather than
   believed.

## Follow-up ideas, ranked by value

Ranked by what each one buys against what it costs. The first five make a claim
this document or the README already makes true; the next few remove a cost that
either every consumer or every release pays; the rest are cheap, small, or a
decision about scope rather than work. Ideas marked *new* are ones this document
had not argued before this list; nothing here is promised.

1. **A `suites` table for the Guile half.** `nix flake check` builds every package
   and runs five ERT suites; it runs no Veritas suite at all, so a library that
   breaks its own tests is caught by its project's CI or by nobody. It ranks first
   because it is the one remaining claim that is simply false — the README says the
   check tests the set, and the set's own test framework is sitting in its package
   list. The Emacs flake already builds a `runCommand` per suite, copying the tree
   out of the read-only store, setting `HOME=$PWD` and running it from source, and
   that is the shape to copy. The hard part is that each project's suite needs its
   own environment — a `migrations` directory, a SQLite file, a `runtime-path` — so
   it is a table of invocations rather than a loop.
2. **A binary cache from CI.** The largest user-visible change available: publish
   every package's closure per system to a substituter and document the
   `nix.settings.substituters` lines. It is what makes a Guile package in Nix
   usable on a first install rather than after a five-minute build, and so the
   difference between a package source and a source tree. The hard part is not the
   push; it is trust and staleness — a cache serving a closure for a lock nobody is
   on is worse than no cache, so CI must push on the commit the lock names, and the
   flake should carry the substituter in `nixConfig` so a consumer is not told
   twice.
3. **Tests for `maak.scm` — *new*.** The release tooling is the only hand-written
   logic in this repository: version ordering that must put `v0.9.10` after
   `v0.9.9`, `flake.lock` read through a generated Nix expression, the flake file
   that declares a pin found by scanning three files, a tag moved by string
   replacement. None of it has a test. Every release passes through it, and its
   failure mode is not a red check but a channel pinned at the wrong revision. The
   set packages Veritas, which is what its own projects test with, so the run
   belongs in `checks` beside the suites: a table of comparisons for `version<?`,
   and a throwaway `flake.lock` with a pin that has to be found, moved and
   rewritten, covers most of the risk for very little code.
4. **`flake.nix` and `flake.lock` made to agree — *new*.** `check-updates` reads
   the lock and never the flake file, so a tag bumped in `flake.nix` and not
   relocked is reported as an ordinary update and then fails inside `maak update`
   with "the pin is written differently now" — the actual mistake, a forgotten
   `nix flake lock`, named nowhere. Comparing each declared ref with the locked one
   is a string compare, and it is the cheapest guard a release can have. Two
   smaller honesty gaps belong with it: a pin whose lock ref is a branch
   (`veritas-el`, `welkomscherm-el`) is a project tracking `trunk` on purpose and
   should be reported as a tracker rather than as a pin that keeps moving; and
   `maak update` should build the revisions it is about to record, which is
   `nix-update`'s discipline and the one step a release must not leave to whatever
   runs next.
5. **`devShells` and `formatter`.** A development shell, and `nixfmt` as the
   `formatter` so `nix fmt` works and the check can fail on an unformatted flake.
   Twenty lines each and no risk — the `forAllSystems` helper the flake already has
   is the whole scaffold — and they turn `nix develop` from an error into the
   obvious way to work on the set. It ranks here rather than first only because it
   changes nothing about what the set builds.
6. **One nixpkgs, verified — *new*.** `follows` keeps the set on one nixpkgs, but
   each half carries a lock of its own, and those locks pin a nixpkgs nobody has
   looked at since: today both name one 28 days older than the set's. CI checks the
   halves, so each half is built twice — once on the set's nixpkgs, once on its
   own — and neither run validates the other; a `?dir=emacs` consumer gets the older
   nixpkgs, which no `nix flake check` at the root ever builds, while the root's
   check proves something about a combination that a `?dir=` consumer never takes.
   Either the update moves the half locks with the set — a `nix flake lock` in
   each, then the halves read back in — or a check says the three disagree. Silence
   is the one indefensible option, because "one nixpkgs" is the claim that makes
   splitting into three flakes worth it.
7. **Smoke checks for the three interfaces the README documents — *new*.** The
   README promises three things that nothing tests: that `nix run` works for the
   eighteen programs, that each of the four overlay outputs behaves as its row
   says, and that an installed elisp package loads. An `app` names
   `${drv}/bin/${drv.meta.mainProgram or name}` and no `checks` entry asserts that
   path exists, so a renamed binary is found by the first `nix run` rather than by
   CI; the per-package overlays are never evaluated, so one that names a source
   that no longer exists ships silently; and the ERT suites run from the source
   tree, so the byte-compiled artifact a user installs is never loaded. Three small
   `checks` entries, each a `runCommand`, close the distance between what the
   README says and what a green run proves.
8. **`maak check-deps`: the fork as a queue with a known exit — *new*.** The health
   metric this document settles on is the number of `guile-deps` entries trending
   to zero, and nothing measures it. Asking nixpkgs whether `guile-uuid` is a
   package yet is one evaluation, and it is the answer that turns "each entry is
   meant to disappear" into a line in the release report. The same query over the
   thirty-five names says which ones the overlay now shadows rather than adds,
   which is the number that says whether the set is still needed or merely still
   maintained. `maak.scm` already has the shape — a scan, a report, a line per
   input — so this is the cheapest item here that changes a decision.
9. **Make the set's own tag the release — *new*.** The repository is tagged one
   hundred and fifteen times and nothing inside it refers to a tag: the quick start
   fetches a URL with no ref, so a consumer tracks `trunk`, and the tag name is the
   only place the set's version exists at all. Every project here is pinned to a tag
   by a file that would not accept a bare branch; the set asks of its projects what
   it does not do itself. The work is a paragraph and a `maak release` that cuts the
   tag once the check is green — which is also what would make the AI policy's
   release gate a command rather than a habit.
10. **A documentation check, with the licence column inside it.** The README has a
    licence column for thirty-five packages and nothing verifies it; a `checks`
    entry asserting that every package declares `meta.license`, that none is
    unfree, and that each matches the table keeps a claim that currently rests on
    care. The same pass should cover the rest of the table — every attribute in
    `packages` named there, the counts in the subtitle and the badge, the platform
    claims against `meta.platforms` — because this document itself said thirty-one
    packages and thirteen programs where the flake has thirty-five and eighteen,
    which is exactly the rot such a check is for.
11. **A CI matrix, starting with the free half.** One `ubuntu-latest` job per flake
    today, so `aarch64-linux` is never built and `aarch64-darwin` never tested,
    though both are in `systems`. The hard part is cost, and the first step need
    not pay it: evaluating each package's `drvPath` for the other two systems on
    the x86_64 runner catches an expression that no longer evaluates on Darwin for
    almost nothing, and leaves the builds and the suites for when a native runner
    is worth its price.
12. **A scheduled `check-updates` — *new*.** `check-updates` is a task somebody has
    to remember to run, so the channel ages between releases and its report is read
    only when a release forces it. A weekly job with the network and a token can
    run the same scan and open one issue — or update the one it opened — naming the
    pins that moved. It is the difference between a tool that answers a question
    and a process that asks it.
13. **A `lib` output.** So a consumer with their own nixpkgs can instantiate the
    set without copying the overlay plumbing:
    `nix-jointhefreeworld.lib.packagesFor pkgs`, the same function `packages` calls
    internally. Cheap, and it is what a consumer embedding this set in a larger
    system currently has to reimplement out of an overlay.
14. **Session modules for the Wayland programs — *new*.** A bar, a launcher, a lock
    screen, a notification daemon and a night-light daemon are not things a user
    installs so much as wires: systemd user units, a compositor's `exec-once`, a
    session's environment. Nothing here provides that, so every consumer writes it
    again, and the programs that need it most are the ones this set exists for. A
    `nixosModules`/`homeManagerModules` output exposing `services.jointhefreeworld.*`
    is the largest audience this set could gain — and the largest scope change on
    this list, since it is configuration rather than pins, it cannot be verified by
    building a derivation, and it is worth nothing to a Guix user. A decision
    before it is work.
15. **Cheap and small, and speculative where marked — *new*.** A retired name
    (`dusk`, `sill`, `flit`, `mural`, `bibelot`, `chime`, `hasp`) could throw an
    error naming its replacement, so an older lock fails with a sentence rather
    than `attribute 'dusk' missing`. A `checks` entry could report what a Darwin
    run skipped, though `checks` is a set and a set cannot say what is not in it
    without a wrapper. An `sbom` generated from a release's closure would answer
    "which of these projects is in my system, at which revision" from an artefact
    rather than from a lock file, and a per-package documentation index — the
    `--help` for eighteen programs, the module list for seven libraries — generated
    from the built derivations would make the README's table a summary rather than
    the only copy. Both are worth it if a consumer asks.

## Compared to related projects

| Project | What it is | Where nix-jointhefreeworld differs |
| --- | --- | --- |
| nixpkgs | The monorepo every Nix user already has: ~100,000 packages, one repository, one giant set of expressions. | This set owns pins, not recipes — every build lives in the project's own repository — so it can never carry a stale copy of how something is built. nixpkgs' breadth is what this deliberately does not compete with: five of its entries exist here only because nixpkgs has none yet. |
| NUR (Nix User Repository) | One flake aggregating community repositories, addressed as `nur.repos.<owner>.<package>`, with `flake = false` inputs per repository. | The closest structural relative, and the same `flake = false` idiom. NUR pools *many people's* packages behind one namespaced attribute; this set is one author's, and bets on overlays — four of them, one for the Emacs package scope and one per package — rather than on a single `repos` namespace, so its packages can replace nixpkgs copies in place. |
| flake-utils | The small library behind `eachSystem`, `eachDefaultSystem` and `mkApp`, used by most flakes that support several systems. | This flake's `forAllSystems` is the four lines `flake-utils` would give it, so the dependency is not worth taking for one function — and the flake's `apps` and `checks` need `meta.mainProgram` and `meta.availableOn` handling that a generic helper does not do. |
| flake-parts | A module system for flake outputs, so a large flake is described as composable parts with options rather than as nested attribute sets. | `flake-parts` pays off when several people contribute to one flake's outputs. Three flakes of ~150 lines each do not need a module system, and the split into `emacs/` and `guile-deps/` already gives the composability that matters here: a consumer fetches only the half they want. |
| nix-update | The standard tool for bumping a package's `version` and hashes: `nix-update --flake attr`, with `--version`, `--rev` and `--branch` modes. | `maak check-updates`/`update` is an in-house version of the same job, narrowed to what a *set of separately versioned repositories* needs: one report over every pin, tag comparison the way `sort -V` does it, branch pins moved by `nix flake update`, halves relocked inside out, and held pins with reasons. `nix-update` would still be the right tool for a hash-bearing expression inside one project. |
| Cachix, nix-community's cache | Hosted binary caches and the tooling to push to them, so a flake's closure is downloaded rather than built. | This set has no cache at all, which is its largest functional gap. Adding one is second in the ladder above, and it is the difference between a package source and a source tree. |
| devenv, numtide/devshell | Frameworks for declaring development shells with services, processes and per-shell packages. | Both are heavier than what this needs: a `devShells` output with the project's dependencies in `nativeBuildInputs` is `mkShell`, and taking a framework to get it would be the first heavyweight dependency in a repository whose only dependency is nixpkgs. |

What the others do that this could still add: `nix-update`'s discipline of
verifying that a new revision builds before it is recorded, which `maak update`
leaves to `nix flake check` afterwards and a release should not (item 4 above);
Cachix's substitution, without which every consumer pays for the whole set;
`flake-utils`'s `eachSystem` brevity, a convenience rather than a capability; and
`flake-parts`' habit of exposing every output as a named, documented part, which
would make `nix flake show` a better answer than the README table.

Where it is ahead and should stay ahead: **the expression lives in the project's own
repository**, so packaging cannot drift from the thing packaged and one file serves
both the Guile user and the Nix user; **attribute names are nixpkgs' own**, so the
overlay replaces rather than shadows and `pkgs.maak` means one thing; **three
flakes with one nixpkgs** (`follows`), so a consumer takes the half they need and
still gets a single pin; **per-package overlays** built against the whole set, so
installing one name does not break its siblings; **lazy package attributes**, so
one project's broken expression is one project's failure; and **a release task that
treats an unpackagable release as a documented hold** rather than a failed run.

## In the long run

**A set that owns pins and nothing else stays small.** The bet is on the
`flake = false` + `callPackage` arrangement: thirty-five packages with no build
recipe here at all, and so no way for a recipe here to be wrong about a project
over there. Anything that would put a derivation in this tree — a patch, an
override, a `postInstall` — is a small defeat of that idea, paid for by fixing the
project's own expression.

**The forks are meant to shrink to nothing.** `guile-deps` is a staging area for
five packages nixpkgs lacks, each read from a branch a pull request can merge, and
each entry designed to be deleted. A package set whose fork grows is a set that
has stopped contributing upstream; the health metric worth watching is not the
package count but the number of `guile-deps` entries, and it should trend to zero.

**Emacs users should never pay for Guile.** The three-flake split is a bet that
the two audiences are genuinely different — an Emacs configuration wants five
small repositories and no compiler — and that the cost of maintaining one extra
lock is far below the cost of making every elisp user fetch a Scheme toolchain.
Splitting further, if a third audience appears, is the same move again.

## Getting involved

`nix flake check` in each of the three directories is the whole gate, and what CI
runs. `maak check-updates` opens a release honestly and `maak update` moves what it
finds; `nix run .#maak -- --list` shows both from a checkout. The ladder above is
the working order for the gate itself: the first items are the ones that make `nix
flake check` mean what this document says it means, and the rest remove either a
cost every consumer pays or a report nobody reads. Packaging bugs, missing
platforms and README corrections belong here; a bug in a program belongs in that
program's repository.

*This document describes intent, not commitments: it names directions the project
would like to take, and no item in it is promised for any release.*

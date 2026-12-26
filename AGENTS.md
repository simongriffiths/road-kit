<!-- road-atlas -->
> **Cross-repository state lives in `../road-atlas`.** Before starting, read its `INDEX.md` and any
> open ledger entry naming this repository. Findings that change what another repo should do belong
> there, not only here. This file still governs how you work inside this repository.
<!-- /road-atlas -->

Where the work stands and where to start: `../road-atlas/road-kit/docs/HANDOFF.md`. That repository is
private and also holds the design notes that comments call "spec-patch NN". The current rules are in
`spec/`, listed in `spec/framework-spec-index-v1.md`.

Oracle database work must use bin/run-sql.sh.

Before database work:

1. Search engineering history.
2. Search by task description.
3. Search by object names.
4. Search by Oracle errors.
5. Review similar previous runs.
6. Include an INTENT block.
7. Execute through run-sql.sh.
8. Review outcome and logs.
9. Avoid repeating previous failed approaches unless explaining why the new approach differs.

The engineering history exists to provide experience, not merely audit records.

## Pattern catalogue

- Before building a capability, check `../road-atlas/patterns/INDEX.md` and the relevant `PATTERNS.md` for an existing pattern. Reuse or adapt it where it fits.
- If a change adds, moves, renames or materially changes a reusable pattern, update this repo's `PATTERNS.md` in the same commit.
- Never rename or delete a slug. Mark replaced patterns `superseded` and name the replacement.

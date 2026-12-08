# Phase <N>: <name>

Goal: <one sentence>
Depends on: Phase <N-1>
Test cases this phase must pass: see testcases/phase-<N>.md

## Tasks

### T-<N>.1 <title>
- Requirements: R-00x
- Coder: lite | full
- Files it may modify: `path/a.py`, `path/b.py`
- Depends on: —
- Description: <precise: function signatures, fields, behaviour, error cases>
- Done when: <specific tests pass, specific behaviour visible>

### T-<N>.2 <title>
...

## Parallel batches
- Batch 1 (no shared files): T-<N>.1, T-<N>.3
- Batch 2: T-<N>.2 (after T-<N>.1)

## Definition of done for the phase
- [ ] All phase TCs PASS (automated + hands-on)
- [ ] Earlier phases' automated tests still pass (regression)
- [ ] No open Blocker/Major issues for this phase
- [ ] traceability.md updated

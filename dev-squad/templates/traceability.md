# Traceability: <feature name>

Every requirement must end with passing evidence. This table is the proof that the feature is complete.

| Requirement | Priority | Tasks | Test cases | Latest evidence | Status |
|---|---|---|---|---|---|
| R-001 | Must | T-1.1, T-1.2 | TC-R001-01..04 | run-004 | ✅ all pass |
| R-002 | Must | T-2.1 | TC-R002-01..03 | run-005 | ❌ TC-R002-03 fails (BUG-007) |
| NFR-001 | Must | T-4.2 | TC-NFR001-01 | — | ⏳ not run |

Legend: ✅ all pass · ❌ failing · ⏳ not run yet · ⚠️ flaky / partial

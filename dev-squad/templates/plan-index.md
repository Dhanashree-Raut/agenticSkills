# Implementation plan: <feature name>

Version: <n> · Review status: <draft / in review / approved> · Requirements covered: R-001..R-0xx, NFR-...

## 1. Problem and constraints
- Requirements covered:
- Expected load / volume:
- Existing system to fit into (from context/codebase.md):
- Hard constraints:

## 2. Approach options
| Option | Summary | Pros | Cons | Risk | Effort |
|---|---|---|---|---|---|
| A | | | | | |
| B | | | | | |

**Chosen:** <option> because <reason>. (Recorded as ADR-00x.)

## 3. Architecture
### 3.1 Components
```mermaid
flowchart LR
  A[Client] --> B[API]
  B --> C[(DB)]
```
### 3.2 Data flow
1.
### 3.3 Data model and migrations
| Table / model | Change | Fields | Indexes |
|---|---|---|---|
### 3.4 API contracts
| Method | Path | Request | Response | Errors | Auth |
|---|---|---|---|---|---|

## 4. Tech stack and libraries
| Library | Version | Purpose | Why this | Alternatives rejected | Maintained / license |
|---|---|---|---|---|---|

## 5. Reliability
| Failure mode | Where | Handling (timeout / retry / idempotency / transaction / fallback) |
|---|---|---|
Logging: <what is logged, at which level, what is never logged>

## 6. Scalability
- Expected load and headroom:
- Bottlenecks and handling (pagination, async jobs, caching, indexes, batching):
- What breaks first at 10×, and the plan for it:

## 7. Security
- Authn/authz per action:
- Input validation and injection protection:
- Secrets handling:
- Sensitive data never logged:

## 8. Phases
| Phase | Goal | Tasks | Lite / full | Definition of done |
|---|---|---|---|---|
| 1 Basic | happy path end to end | | | |
| 2 Mid | validations, alternate flows | | | |
| 3 Edge | edge cases, failure handling | | | |
| 4 Hardening | security, performance, observability | | | |

# Test cases: <requirements | phase N>

Changes in this version: <for R-TC updates>

| TC ID | Req | Level | Method | Preconditions | Steps | Test data | Expected result |
|---|---|---|---|---|---|---|---|
| TC-R001-01 | R-001 | basic | Playwright UI | logged in as BA | 1. open upload page 2. upload valid file | sample_valid.xlsx | success message, 10 rows saved |
| TC-R001-02 | R-001 | mid | curl API | | POST /upload with missing column | missing_col.xlsx | 422 with field error |
| TC-R001-03 | R-001 | edge | pytest | | upload 0-row file | empty.xlsx | rejected, nothing saved |
| TC-R001-04 | R-001 | security | curl API | logged in as viewer | POST /upload | sample_valid.xlsx | 403, nothing saved |

Levels: basic · mid · edge · security
Methods: unit · integration · Playwright UI · curl API · DB check · exploratory

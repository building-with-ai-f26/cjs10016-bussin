| # | Input | Kind | before (of 4) | after (of 4) | What changed |
|---|---|---|---|---|---|
| 1 | `NYU Tandon` | normal | 4 (✓✓✓✓) | 4 (✓✓✓✓) |  |
| 2 | `NYU Langone Health` | normal | 4 (✓✓✓✓) | 4 (✓✓✓✓) |  |
| 3 | `Union Square` | normal | 4 (✓✓✓✓) | 4 (✓✓✓✓) |  |
| 4 | `Washington Square Park` | normal | 4 (✓✓✓✓) | 4 (✓✓✓✓) |  |
| 5 | `Barclays Center` | normal | 3 (✓✓✗✓) | 4 (✓✓✓✓) | before: call: tooFar |
| 6 | `tandn` | messy | 1 (✗✗✗✓) | 4 (✓✓✓✓) | before: top result: Tandni, Himachal Pradesh, India; not in the first three rows; call: tooFar |
| 7 | `palladium` | messy | 2 (✗✓✗✓) | 4 (✓✓✓✓) | before: top result: Palladium Times Square, 1515 Broadway, New York, NY 10036, United States; call: tooFar |
| 8 | `6 metrotech` | messy | 4 (✓✓✓✓) | 4 (✓✓✓✓) |  |
| 9 | `Boston Logan Airport` | adversarial | 4 (✓✓✓✓) | 4 (✓✓✓✓) |  |
| 10 | `!!!🚌!!!` | adversarial | 2 (✓✗✓✗) | 4 (✓✓✓✓) | before: blank list, no message; nothing on screen |

**before: 32/40** (R1 8/10, R2 8/10, R3 7/10, R4 9/10)
**after: 40/40** (R1 10/10, R2 10/10, R3 10/10, R4 10/10)

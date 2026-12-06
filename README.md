# Expense Split Ledger

An offline, dependency-free Perl CLI for checking a shared-expense ledger. It shows exactly who was allocated each cent, then suggests payments that zero every participant's balance. It doesn't connect to banks, send money, or store the ledger.

## Quick start

Use 64-bit Perl 5 with its core JSON::PP module:

```sh
perl split-ledger.pl examples/weekend.json
prove -v t
```

In the sample, Ada paid for groceries, Bo paid for tickets, and Cy covered parking. The output suggests Bo pays Ada 300 cents and Cy pays Ada 1,133 cents. The first grocery share receives the extra cent: 801 + 800 + 800 = 2,401.

## Input

Use one currency per ledger and integer cents, with no more than 8 digits per expense. List 1–100 distinct participant IDs and up to 10,000 expenses. Every expense has a unique ID, known payer, positive cents, and at least one participant with a positive integer weight (up to 8 digits). Participants omitted from the weight map owe nothing on that expense. The payer may also be in the map. IDs use letters, digits, underscores or hyphens.

```json
{"participants":["ada","bo"],"expenses":[
  {"id":"dinner","payer":"ada","cents":1001,"weights":{"ada":1,"bo":2}}
]}
```

## How it works

The CLI first assigns each share its whole-cent floor, then gives the remaining cents to participants with the largest fractional remainders. Ties break by participant ID. A participant's balance is total paid minus allocated shares; positive balances are amounts owed to that participant. Suggested payments match debtors and creditors in ID order and are deterministic, but aren't optimized to minimize the number of payments. Refunds and mixed currencies are outside scope.

Exit status is 0 on success or 2 on invalid input. The report is JSON and invalid inputs produce no partial report. Ledger size is capped at 2 MB.

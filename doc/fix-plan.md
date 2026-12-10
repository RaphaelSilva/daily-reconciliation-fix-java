# Fix plan: daily reconciliation

All three fixes go in `Reconcile.java`. Nothing in `check/` or `data/` is touched.

## Starting point

`java Reconcile.java` prints `amount_mismatch` for P-1001 to P-1008. `java check/Check.java` reports 0/3 fixes working.

P-1009 (`missing_at_bank`) and P-1010 (`not_in_ledger`) are already correct and must not change.

## Order of work

1. Fix 1 (amounts), because while every line says mismatch the other fixes cannot be seen working.
2. Fix 3 (duplicates), a small change in one function.
3. Fix 2 (returns), which touches the most code.

Run `java Reconcile.java` after each fix.

## New imports

```java
import java.math.BigDecimal;
import java.util.HashSet;
import java.util.Set;
```

## Fix 1: compare amounts in cents

**Cause.** Line 40 compares the ledger amount in dollars (125.50) to the bank amount in cents (12550).

**Change.** Convert the ledger amount to cents with `BigDecimal`, then compare two `long` values.

```java
/** Ledger dollars ("125.50") to cents (12550), exactly. */
static long toCents(String dollars) {
    return new BigDecimal(dollars.trim()).movePointRight(2).longValueExact();
}
```

In `reconcile()`:

```java
} else if (toCents(row.get("amount")) == settled.get(pid)) {
```

**Why not `double`.** `19.99 * 100` is 1998.9999999999998 in floating point, so P-1002 would still fail. `BigDecimal` built from the string is exact.

**Result.** P-1001 to P-1006 and P-1008 show `matched`. P-1007 still shows `amount_mismatch` until fix 3.

## Fix 3: count each trace number once

**Cause.** `settledCents()` adds every `CREDIT` line. T-5007 is in the file twice, so P-1007 sums to 500000 cents instead of 250000.

**Change.** Remember the trace numbers already seen and skip repeats.

```java
static Map<String, Long> settledCents(List<Map<String, String>> bank) {
    Map<String, Long> settled = new HashMap<>();
    Set<String> seenTraces = new HashSet<>();
    for (Map<String, String> row : bank) {
        String trace = row.get("trace_id");
        if (trace != null && !seenTraces.add(trace)) continue; // same trace = same money
        if (row.get("type").equals("CREDIT")) {
            String pid = row.get("payment_id");
            settled.merge(pid, Long.parseLong(row.get("amount_cents")), Long::sum);
        }
    }
    return settled;
}
```

**Why the key is `trace_id`.** Two different trace numbers for one payment are two real parts and both count. Deduplicating by payment id or by amount would drop real money.

**Result.** P-1007 shows `matched`.

## Fix 2: report returned payments

**Cause.** Only `CREDIT` lines are read. The `RETURN` line for P-1004 (T-5011) is ignored, and nothing ever produces `returned`.

**Change.** Collect the payment ids that have a `RETURN` line, and mark every one of them `returned` in `reconcile()`, whether or not the payment is in our ledger.

```java
/** Payment ids that have at least one RETURN line at the bank. */
static Set<String> returnedIds(List<Map<String, String>> bank) {
    Set<String> returned = new HashSet<>();
    for (Map<String, String> row : bank) {
        if (row.get("type").equals("RETURN")) returned.add(row.get("payment_id"));
    }
    return returned;
}
```

In `reconcile()`, the ledger loop stays as it is. The returns are applied last, just before `return results;`, so they override any other result:

```java
for (String pid : settled.keySet()) {
    results.putIfAbsent(pid, "not_in_ledger");
}
for (String pid : returnedIds(bank)) {
    results.put(pid, "returned"); // a RETURN line wins over every other result
}
return results;
```

**Why the returns are applied last, with `put`.** P-1004 has a credit of 120000 cents that equals the ledger amount, so the ledger loop labels it `matched`. The return must replace that label.

**Result.** P-1004 shows `returned`.

## Expected report

| Payment | Result |
|---|---|
| P-1001, P-1002, P-1003 | `matched` |
| P-1004 | `returned` |
| P-1005, P-1006, P-1007, P-1008 | `matched` |
| P-1009 | `missing_at_bank` |
| P-1010 | `not_in_ledger` |

## Verification

```
java Reconcile.java
java check/Check.java
```

The checker should report 3/3 fixes working and "Today's report as finance expects it: yes".

## Decision: a return for a payment not in our ledger

The README does not say what to report for a `RETURN` line whose payment is not in our ledger, and the checker does not test it.

**Decision: show `returned` for any payment with a `RETURN` line.** This follows the README rule literally ("A payment with a `RETURN` line must show `returned`") and makes sure no bank line disappears from the report.

| Bank lines for a payment not in our ledger | Report shows |
|---|---|
| `CREDIT` and `RETURN` | `returned` |
| `RETURN` only | `returned` |
| `CREDIT` only | `not_in_ledger` (unchanged) |

**Trade-off.** For such a payment the report no longer says that we have no record of it. Worth confirming with finance which label they prefer.

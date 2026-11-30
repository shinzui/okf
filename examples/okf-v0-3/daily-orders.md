---
type: Attested Computation
title: Daily orders
description: Count orders for the requested day.
generated:
  by: analyst/2.1
  at: 2026-11-28T08:30:00-08:00
verified:
  by: human:casey
  at: 2026-11-30
  x-example-review:
    response:
      checked: true
sources:
  resource: references/orders.csv
  author: team:operations
  last_modified: 2026-11-30
stale_after: 2027-01-01T00:00:00Z
runtime: sql
parameters:
  name: day
  type: date
attester:
  resource: references/refresh.md
---
# Daily orders

See the [refresh contract](references/refresh.md).

## Computation

```sql
SELECT COUNT(*) FROM orders WHERE order_date = :day;
```

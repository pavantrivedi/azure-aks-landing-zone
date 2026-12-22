# Runbook

Each alert in `infra/main.tf` links to a section here. Start with **check**, act with **fix**, and write
the review afterwards using the template at the bottom.

## AKS node CPU

**Alert:** node CPU above 80% for 15 minutes.

Check:

```bash
az aks get-credentials -g rg-orders-<env>-workload -n aks-orders-<env>
kubectl top nodes
kubectl top pods -A --sort-by=cpu | head -20
kubectl get hpa -A
```

Fix:

- One pod using most of the CPU: check its recent deploy and roll back with
  `kubectl rollout undo deploy/<name> -n <ns>`.
- Load is spread out and the HPA is at its maximum: raise `maxReplicas`; the user pool autoscaler adds
  nodes up to `aks_user_max_count`.
- The pool is at its maximum: raise `aks_user_max_count` in `env/<env>.tfvars` and run the pipeline.

## PostgreSQL CPU

**Alert:** CPU above 85% for 15 minutes.

Check the slowest queries (needs `pg_stat_statements`):

```sql
SELECT query, calls, round(mean_exec_time) AS ms_avg
FROM pg_stat_statements
ORDER BY total_exec_time DESC
LIMIT 10;
```

Also check active connections in Log Analytics (`AzureDiagnostics | where Category == "PostgreSQLLogs"`).

Fix:

- A new query is missing an index: add the index, then confirm `ms_avg` drops.
- Connection storm after a deploy: restart the offending deployment; consider PgBouncer.
- Sustained growth: move up one SKU size in `postgres_sku` (causes a short failover with HA on).

## Messages piling up in the dead-letter queue

**Alert:** at least one message in the `orders` dead-letter queue (maximum over 15 minutes above 0).

Check: in the Service Bus explorer, open `orders` → dead-letter and read `DeadLetterReason`.

Fix: correct the bug in the Function, deploy, then resubmit the dead-lettered messages.

## Incident review template

```
Title:
Date and duration:
Impact: who was affected and how
Timeline: detection -> mitigation -> resolution (with times)
Root cause:
Why it was not caught earlier:
Actions: owner, due date, ticket
```

# breaker proofs

Machine-checked Lean proofs of the circuit breaker FSM invariants, ported
from crawlkit ITER-03 (YP-CRAWL-CIRCUITBREAKER-001 v2.0.0) against the
`breaker` 2.0.0 API: `CircuitBreakerConfig::consecutive_failures` (trip
threshold), the `BackoffStrategy` wait (cooldown), and
`CircuitBreaker::is_allowed` (admission).

## Build

Requires `elan` (the Lean 4.35.0 toolchain is fetched automatically).
Mathlib is pinned at v4.35.0. The first `cache get` downloads a large
Mathlib build cache; that is expected.

```sh
lake exe cache get!   # fetch Mathlib build cache (large download)
lake build            # must be clean: zero sorry, zero axioms
```

## Theorems (`BreakerProofs/ProofBreaker.lean`)

| ID | Theorem | Statement |
|----|---------|-----------|
| CB-1 | `admits_open_false` | `is_allowed` refuses dispatch while Open |
| CB-2 | `cooldown_correct` | Open→HalfOpen only at t ≥ t_open + cooldown |
| CB-3 | `no_flap` | within the cooldown the circuit stays Open |
| CB-4 | `failure_count_monotone` | each Closed failure opens the circuit or strictly increments the streak |
| CB-5 | `eventual_recovery` | consecutive successes from HalfOpen reach Closed |
| CB-6 | (definitional) | `step`/`runF` are total pure functions |

CB-6 needs no theorem statement: `step` and `runF` are defined as total,
pure Lean functions with no wall-clock reads and no RNG, so determinism
holds by construction (`rfl` at any fixed state/event).

## Adaptations vs. crawlkit

- `admits` mirrors `is_allowed`, which admits `HalfOpen` too; probe
  admission is bounded there by `half_open_max_calls` permits, modeled as
  the single probe in flight in `St.halfOpen`. Safety reduces to CB-1.
- `threshold` ↔ `consecutive_failures`; `cooldown` ↔ the backoff wait
  (fixed wait in the model; exponential/jitter only change the value).

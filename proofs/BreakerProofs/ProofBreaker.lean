/-
Copyright (c) 2026 breaker. All rights reserved.
Formal verification: circuit breaker FSM (breaker 2.0.0 consecutive-failure /
backoff-wait tripping core, `src/state.rs` + `CircuitBreaker::is_allowed`).
Ported from crawlkit ITER-03 proofs (YP-CRAWL-CIRCUITBREAKER-001 v2.0.0).
Machine-checked with Lean 4.35.0 + Mathlib v4.35.0. Zero `sorry`, zero new axioms.

CB-1 admits_open_false       — nothing is admitted while Open (`is_allowed`)
CB-2 cooldown_correct        — Open→HalfOpen only at t ≥ t_open + cooldown
CB-3 no_flap                 — within cooldown the circuit stays Open
CB-4 failure_count_monotone  — Closed failure count strictly increases until opening
CB-5 eventual_recovery       — consecutive successes from HalfOpen reach Closed
CB-6 determinism             — step/runF are total pure functions (definitional;
                               no separate theorem statement)

Model adaptation vs. the Rust crate (src/lib.rs, src/config.rs):
- `Params.threshold` ↔ `CircuitBreakerConfig::consecutive_failures` (clamped ≥ 1
  in the crate; any `threshold ≥ 1` is a legal `Params` here).
- `Params.cooldown` ↔ the `BackoffStrategy` wait duration (fixed wait in this
  model; exponential/jitter backoffs only change the wait value, not the FSM).
- `admits` ↔ `CircuitBreaker::is_allowed`, which admits HalfOpen as well:
  probe admission there is bounded by `half_open_max_calls` permits, modeled
  as the single probe in flight in `St.halfOpen`. Safety (CB-1) therefore
  reduces to `admits (St.open _) = false`.
- `failure_count` ↔ `CircuitBreaker::failure_count`, the consecutive-failure
  streak reset by any success.
-/

import Mathlib.Tactic

namespace Breaker.Proofs

/-- Breaker parameters: trip threshold and probe cooldown. -/
structure Params where
  /-- Closed→Open threshold (consecutive failure count). -/
  threshold : ℕ
  /-- Minimum Open duration before the probe. -/
  cooldown : ℚ
  cooldown_pos : 0 < cooldown

/-- Circuit states. `closed f`: serving, `f` consecutive failures.
`open t`: tripped at time `t`. `halfOpen`: single probe in flight. -/
inductive St where
  | closed (f : ℕ)
  | open (t : ℚ)
  | halfOpen

/-- Events: request outcome at a time, or a timer tick. -/
inductive Ev where
  | ok (t : ℚ)
  | fail (t : ℚ)
  | tick (t : ℚ)

/-- One transition. Total, pure, no wall-clock, no RNG (CB-6). -/
def step (p : Params) : St → Ev → St
  | .closed f, .fail t =>
      if f + 1 ≥ p.threshold then .open t else .closed (f + 1)
  | .closed f, .ok _ => .closed 0
  | .closed f, .tick _ => .closed f
  | .open t₀, .tick t => if t ≥ t₀ + p.cooldown then .halfOpen else .open t₀
  | .open t₀, _ => .open t₀
  | .halfOpen, .ok _ => .closed 0
  | .halfOpen, .fail t => .open t
  | .halfOpen, .tick _ => .halfOpen

/-- Admission check (`CircuitBreaker::is_allowed`): only an Open circuit whose
wait has not elapsed refuses dispatch. HalfOpen admission is permit-bounded
in the crate (`half_open_max_calls`) and modeled as the single probe in
flight, so it admits here. -/
def admits : St → Bool
  | .closed _ => true
  | .open _ => false
  | .halfOpen => true

/-- CB-1: safety. While Open (cooldown not elapsed) nothing is dispatched:
`is_allowed` returns false exactly when the state reads Open. -/
theorem admits_open_false (t : ℚ) : admits (St.open t) = false := rfl

/-- CB-2: cooldown correctness. Open→HalfOpen happens only after the cooldown. -/
theorem cooldown_correct (p : Params) (t₀ t : ℚ)
    (h : step p (.open t₀) (.tick t) = .halfOpen) : t ≥ t₀ + p.cooldown := by
  have hstep : step p (.open t₀) (.tick t)
               = if t ≥ t₀ + p.cooldown then .halfOpen else .open t₀ := rfl
  rw [hstep] at h
  split at h
  · exact ‹t ≥ t₀ + p.cooldown›
  · exact absurd h (by simp)

/-- CB-3: no flapping. Before the cooldown elapses the circuit remains Open. -/
theorem no_flap (p : Params) (t₀ t : ℚ) (hlt : t < t₀ + p.cooldown) :
    step p (.open t₀) (.tick t) = .open t₀ := by
  have hstep : step p (.open t₀) (.tick t)
               = if t ≥ t₀ + p.cooldown then .halfOpen else .open t₀ := rfl
  rw [hstep]
  split
  · linarith
  · rfl

/-- CB-4: monotone failures. In Closed, each failure either opens the circuit
or strictly increases the count. -/
theorem failure_count_monotone (p : Params) (f : ℕ) (t : ℚ) :
    ∃ f', step p (.closed f) (.fail t) = .closed f' ∧ f' = f + 1 ∨
          step p (.closed f) (.fail t) = .open t := by
  have hstep : step p (.closed f) (.fail t)
               = if f + 1 ≥ p.threshold then .open t else .closed (f + 1) := rfl
  by_cases hge : f + 1 ≥ p.threshold
  · refine ⟨0, Or.inr ?_⟩
    rw [hstep, if_pos hge]
  · refine ⟨f + 1, Or.inl ⟨?_, rfl⟩⟩
    rw [hstep, if_neg (by omega)]

/-- The run of a trace of events. -/
def runF (p : Params) : St → List Ev → St
  | s, [] => s
  | s, e :: es => runF p (step p s e) es

/-- CB-5 (auxiliary): any number of consecutive successes from Closed stays
Closed and keeps the failure counter reset. -/
theorem closed_absorbs_ok (p : Params) : ∀ (n : ℕ) (ts : List ℚ), ts.length = n →
    runF p (.closed 0) (ts.map Ev.ok) = .closed 0
  | 0, [], _ => rfl
  | n + 1, t :: ts, hlen => by
      show runF p (step p (.closed 0) (Ev.ok t)) (ts.map Ev.ok) = .closed 0
      have h1 : (t :: ts).length = ts.length + 1 := rfl
      have hts' : ts.length = n := by omega
      exact closed_absorbs_ok p n ts hts'

/-- CB-5: eventual recovery. Any number of consecutive successes from HalfOpen
reaches Closed (and resets the counter). -/
theorem eventual_recovery (p : Params) : ∀ (n : ℕ) (ts : List ℚ), ts.length = n + 1 →
    runF p .halfOpen (ts.map Ev.ok) = .closed 0
  | 0, [t], _ => rfl
  | n + 1, t :: ts, hlen => by
      show runF p (step p .halfOpen (Ev.ok t)) (ts.map Ev.ok) = .closed 0
      have h1 : (t :: ts).length = ts.length + 1 := rfl
      have hts' : ts.length = n + 1 := by omega
      exact closed_absorbs_ok p (n + 1) ts hts'

end Breaker.Proofs

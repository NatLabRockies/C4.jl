# Formulating Problems

## Data Loading

Resource adequacy assessment, capacity expansion, and economic dispatch / unit
commitment input parameters are stored in a common `SystemParams` data
structure from the `C4.Data` module. Once a valid instance of this data
structure has been created, it can be used to formulate adequacy, expansion,
and dispatch problems.

```@docs
C4.Data.SystemParams
```

## Automatic Iteration

The primary interface for performing automated adequacy-aware capacity
expansion is the `iterate_ra_cem` function in the `C4.IterationModel` module.
This is a wrapper around a resource adequacy - capacity expansion feedback loop,
with the additional option to solve operations-only full chronology dispatches
using the final portfolio plans.

```@docs
C4.IterationModel.iterate_ra_cem
```

## Formulating Problems Directly

In some circumstances, for example a custom iteration process, it may be
preferable to directly formulate and solve
probabilistic adequacy assessments, capacity expansions, or economic dispatch
simulations outside of the provided automatic `iterate_ra_cem` loop. This is
achieved by constructing an instance of the corresponding problem's data
structures and then solving that instance.

```@docs
C4.IterationModel.AdequacyProblem
C4.IterationModel.DispatchProblem
C4.IterationModel.ExpansionProblem
```

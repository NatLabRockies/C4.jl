# Quick Start

## Loading the toy system

C4 ships with a small toy system for testing and demo purposes. You can load
the system with:

```julia
import C4
using C4.Data
datadir = joinpath(dirname(pathof(C4)), "..", "test", "Data", "toysystem")
sys = SystemParams(datadir) # more generally, use SystemParams("filepath/to/my/dataset")
```

With the system loaded, you can now formulate and run unit commitment and/or
economic dispatch, probabilistic resource adequacy assessment, or capacity
expansion optimization problems.

## Running a probabilistic adequacy assessement

To start, we can create an AdequacyProblem to check the resource adequacy of
the exising porfolio. To do this we need to also load an optimization solver
(HiGHS).

```julia
import HiGHS
import JuMP: optimizer_with_attributes, value

using C4.AdequacyModel

optimizer = optimizer_with_attributes(
    HiGHS.Optimizer,
    "log_to_console" => false,
)

# Create an adequacy problem using 1000 Monte Carlo samples
adequacy = AdequacyProblem(sys, optimizer, samples=1000)

# Run the adequacy assessment
adequacy_result = solve(adequacy)

# Check the result
neue_estimates(adequacy_result)
```

The `neue_estimates` function returns the system's estimated normalized
expected unserved energy (NEUE), and the standard error of that estimate, in
parts-per-million (ppm), for each of the system's two potential investment
years. These values are both quite high, indicating that on
average nearly half of the system's demand will go unserved (just under
500,000 ppm in both 2030 and 2050).

## Running an iterative capacity expansion

We can perform a capacity expansion optimization to solve these adequacy issues
as cost-effectively as possible. Given a target NEUE, the `iterate_ra_cem`
function will use EUE cutting planes and adaptive stress periods to
incrementally build up a mapping between potential portfolios and adequacy
outcomes, re-solving adequacy and expansion problems until it identifies a
least-cost solution that meets the adequacy criterion.

```julia
using C4.DispatchModel
using C4.IterationModel

max_neue = 10.0 # 10 ppm NEUE criterion

# Define the chronological representation (starting representative periods)
# to use in the capacity expansion model's operational representation, for
# each investment year to be considered.
# For this small system we can just represent all time periods directly,
# but for larger systems with a longer operating horizon some form of time
# series aggregation would likely be used instead.
chronologies = [fullchronologyperiods(sys)
                for _ in 1:n_investment_years(sys.times)]

# Note that we disable adaptive stress period planning (ASPP) since we're
# already explicitly representing all time periods in the dataset
cem, adequacy_results, _ = iterate_ra_cem(
    sys, chronologies, max_neue, optimizer, nsamples=10_000, aspp=false)
```

With the expansion complete, we can confirm that the final expanded system
meets our adequacy criterion in each investment year, and review what
investment decisions were taken to achieve that:

```julia
# NEUEs should be at or below 10ppm in each investment year
neue_estimates(adequacy_results)

# Convert the CEM results into a new expanded system
sys_built = SystemParams(cem)
display(sys_built)
```

## Running a full chronology dispatch check

Finally, we may wish to check the full chronological operating dispatch for
the expanded system, including operating costs and flexibility constraints. This
is technically unnecessary for this small system, since we chose to include all
operating time periods directly in the capacity expansion optimization.
However, for larger systems using representative periods in the CEM, you may
want to check how well the expansion optimization's operating cost estimate
aligns with the system's true operating costs.

```julia
# Run the full dispatch for the first investment year (2030)

dispatch_2030 = DispatchProblem(
    sys_built, 1, fullchronologyperiods(sys_built), optimizer)

solve!(dispatch_2030)
value(cost(dispatch_2030)) # Get the operating cost of the system in 2030

# Run the full dispatch for the second investment year (2050)

dispatch_2050 = DispatchProblem(
    sys_built, 2, fullchronologyperiods(sys_built), optimizer)

solve!(dispatch_2050)
value(cost(dispatch_2050)) # Get the operating cost of the system in 2050
```

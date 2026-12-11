module DispatchModel

import JuMP
import JuMP: @variable, @constraint, @expression, @objective, value

import IterTools: zip_longest

import ..DispatchableThermalTech, ..DispatchableVariableTech,
       ..DispatchableStorageTech, ..DispatchableSystem,
       ..JuMP_ExpressionRef, ..JuMP_LessThanConstraintRef,
       ..JuMP_GreaterThanConstraintRef, ..JuMP_EqualToConstraintRef, ..varnames!,
       ..availablecapacity, ..nameplatecapacity, ..maxpower, ..maxenergy,
       ..roundtrip_efficiency, ..operating_cost, ..max_unit_ramp, ..num_units,
       ..unit_size, ..min_gen, ..min_uptime, ..min_downtime,
       ..name, ..cost, ..co2, ..cost_generation, ..cost_startup,
       ..co2_generation, ..co2_startup, ..demand,
       ..variabletechs, ..storagetechs, ..thermaltechs,
       ..solve!, ..powerunits_MW, ..N_HOURS_IN_DAY, ..co2_offset_cost

import ..Data: dayidx

using ..Data

include("time.jl")
include("representative_periods.jl")
include("dispatch.jl")
include("sequencing.jl")

export DispatchProblem, DispatchSequence, DispatchDay, DispatchProxyMappings,
       singleperiod, seasonalperiods, monthlyperiods, weeklyperiods,
       seasonalperiods_byyear, monthlyperiods_byyear, weeklyperiods_byyear,
       dailyperiods, fullchronologyperiods,
       n_decision_days, n_represented_days, n_decision_hours,
       n_represented_hours, cost, co2, demand, co2_offset_cost,
       annualized_cost, annualized_co2, annualized_demand, annualized_co2_offset_cost

"""
A `DispatchProblem` combines a JuMP mathematical programming formulation of an
economic dispatch operations problem with its necessary input data parameters.
Unlike an `AdequacyProblem` or an `ExpansionProblem`, a single
`DispatchProblem` corresponds to a single investment year, specified by the
`invyear` postitional input parameter.

    DispatchProblem(sys::SystemParams, invyear::Int,
                    periods::DispatchProxyMappings, optimzer; kwargs...)

`periods` is an instance of a `DispatchProxyMappings` object describing how
operations chronology should be represented in the formulated problem. While an
`ExpansionProblem` typically involves some degree of time series aggregation
to maintain computational tractability, `DispatchProblem`s are often formulated
with a full chronological representation, e.g. with
`periods = fullchronologyperiods(sys, dispatchyear_idx)`.

`optimizer` is a `MathOptInterface`-compatible optimization solver (for
example, provided by the `HiGHS` or `Gurobi` modules).

## Keyword Arguments

`voll` - `Float64` value corresponding to the system's value of lost load /
         unserved energy penalty in \\\$/MWh. Defaults to `NaN`, which indicates a hard
         power balance constraint (the dispatch problem will return as
         infeasible unless supply and demand can be balanced in all time
         periods).

`co2_intensity_max` - `Float64` value specifying the system's carbon intensity
                      target in kg/MWh (g/kWh). Emissions above this threshold
                      will be penalized according to the system's
                      `co2_offset_price`. The default value of `NaN` indicates
                      no carbon target should be enforced.

`co2_offset_price` - `Float64` value specifying the offset cost in \\\$/tonne
                     incurred by carbon emissions above the stated intensity
                     target (see above).

`unit_commitment` - `Bool` value indicating whether to enforce thermal
                    generation minimum dispatch levels and minimum up- and
                    down-time constraints. When set to `true` the dispatch
                    problem is formulated as a mixed integer problem, otherwise
                    it is a continuous linear program.

## Solving `DispatchProblem`s

A `DispatchProblem` is formulated and solved as:

```julia
sys = SystemParams("path/to/data")
dispatch = DispatchProblem(sys, invyear, chronology, optimizer)
solve!(dispatch)
```
"""
struct DispatchProblem{D<:DispatchSequence}

    model::JuMP.Model

    system::SystemParams
    invyear::Int

    dispatch::D

    function DispatchProblem(
        system::SystemParams, invyear::Int, periods::DispatchProxyMappings,
        optimizer;
        voll::Float64=NaN, # $/MWh
        co2_intensity_max::Float64=NaN, # kg/MWh
        co2_offset_price::Float64=999., # $/tonne
        unit_commitment::Bool=true
    )

       length(periods.mappings) == 1 ||
           error("DispatchProblem only supports solving a single " *
                 "DispatchSequence at a time. Formulate a separate " *
                 "DispatchProblem for each desired sequence.")

        # Convert to tonnes/powerunits_MWh
        co2_intensity_max *= powerunits_MW * 1e-3

        m = JuMP.direct_model(optimizer)

        dispatch = DispatchSequence(m, system, invyear, periods, voll=voll,
                                    co2_intensity_max=co2_intensity_max,
                                    co2_offset_price=co2_offset_price,
                                    unit_commitment=unit_commitment)

        @objective(m, Min, cost(dispatch))

        return new{typeof(dispatch)}(m, system, invyear, dispatch)

    end

end

function solve!(prob::DispatchProblem)

    flush(stdout)

    JuMP.optimize!(prob.model)

    JuMP.termination_status(prob.model) == JuMP.OPTIMAL ||
        @error "Problem did not solve to optimality"

end

cost(prob::DispatchProblem) = cost(prob.dispatch)

co2(prob::DispatchProblem) = co2(prob.dispatch)

co2_offset_cost(prob::DispatchProblem) = co2_offset_cost(prob.dispatch)

include("export.jl")

end

module IterationModel

using C4.Data
using C4.AdequacyModel
using C4.DispatchModel
using C4.ExpansionModel

import ..store, ..powerunits_MW
import C4.ExpansionModel: EUECuttingPlaneParams

import Dates: Date, now
import DBInterface
import DelimitedFiles: writedlm
import DuckDB
import JuMP: value

export iterate_ra_cem

"""
Iterates between resource adequacy and capacity expansion steps to find a
least-cost portfolio expansion plan meeting a normalized expected unserved
energy (NEUE) target in each investment year.

    iterate_ra_cem(
        sys::SystemParams,
        base_chronologies::Vector{DispatchProxyMappings},
        max_neue::Float64, optimizer; kwargs...)

`base_chronologies` provides a vector of `DispatchProxyMappings` specifying
how system operations chronologies should be represented for each investment
year. These initial chronologies may be augmented with new stress periods over
the ccourse of the iteration, if
the `aspp` keyword if provided (see below). Chronologies are typically
initialized using one of the representative period selection functions:

```julia
# Define four seasonal representative periods per investment year
chronologies = [seasonalperiods(sys, invyear)
                for invyear in 1:n_investment_years(sys.times)]
```

`max_neue` specifies the probabilistic adequacy target the system should be
expanded to meet in every investment year, in terms of parts-per-million
unserved energy (ppm).

`optimizer` is a `MathOptInterface`-compatible optimization solver (for
example, provided by the `HiGHS` or `Gurobi` modules).

## Keyword Arguments

`outfile` is a `String` filepath indicating the location on the filesystem
to write a DuckDB database of capacity expansion, resource adequacy, and
dispatch results. Defaults to the empty string (`""`), in which case no
database will be created.

`ra_optimizer` allows providing a separate `MathOptInterface`-compatible
optimization solver as an alternative to the value provided in `optimizer`.
This secondary solver
will be used specifically for solving resource adequacy assessment problems.
This can be useful if using a single-instance commerical solver license for
capacity expansion and dispatch, while still wanting to parallelize
probabilistic adequacy asssessment runs (for example, by providing a separate
open source solver). Defaults to the value provided by `optimizer`.

`neue_tol` is a `Float64` specifying the relative convergence tolerance for the
iteration's NEUE target. For example, if `max_neue` is `10.0` and
`neue_tol` is `0.05`, adequacy levels up to 10.5 ppm will still be considered
acceptable. Defaults to `0.001`.

`nsamples` is an `Int` specifying the number of Monte Carlo samples to be used
in probabilistic resource adequacy checks of every dispatch year. If `sys`
provides 10 dispatch years and `nsamples` is set to `1000`, 10 x 1000 = 10,000 years of
operations will be evaluated for each investment year. Defaults to `1000`.

`aspp` is a `Bool` specifying whether adaptive stress period planning should be
used to automatically identify a new critical resource adequacy period in each
iteration step, augmenting the inital `base_chronologies` provided.
Stress periods are currently identified by taking the day with the highest EUE
across all dispatch years in each investment year, as determined by each
resource adequacy assessment check. Defaults to `true`.

`skip_existing_stress_periods` is a `Bool` specifying how stress period
additions should be handled when the maximum EUE day has already been
explicitly included in the capacity expansion problem as a stress period. When
`true` and this situation occurs, no new stress day will be added. When
`false`, the first day before the maximum-EUE day that hasn't already been
chosen as a stress period will be selected instead. Defaults to `false`.

`check_dispatch_invyears` is a variable-length vector of `Int` specifying
which investment years should be dispatched with a standalone full chronology
economic dispatch after the capacity expansion process has converged to a
resource-adequate system. Investment years are specified by their index, not
their value (e.g., if `sys` describes two investment years, 2035 and 2050,
running the dispatch check for 2050 would be specified with the investment year
index `2` rather than the literal year `2050`). Each dispatch year associated
with the investment year will be dispatched independently.
Defaults to the empty vector (no investment years will be checked).

The `co2_intensity_max`, `co2_offset_price`, and `unit_commitment` keywords
are defined consistent with their definitions in `DispatchProblem` (Note that
`unit_commitment` only applies to the capacity expansion stage: adequacy checks
and post-expansion full chronology dispatch checks never use unit commitment).

The `cem_voll` and `check_dispatch_voll` keywords correspond to the `voll`
keyword argument to
`DispatchProblem`, but are used in different contexts (`cem_voll` in the
capacity expansion operations formulation, and `check_dispatch_voll` in the
dispatch check for the years specified in `check_dispatch_invyears`.

The `wacc` keyword argument is defined according to its corresponding
definition in `ExpansionProblem`.

"""
function iterate_ra_cem(
    sys::SystemParams, base_chronologies::Vector{DispatchProxyMappings},
    max_neue::Float64, optimizer; ra_optimizer=nothing,
    neue_tol::Float64=.001,
    nsamples::Int=1000, skip_existing_stress_periods::Bool=false,
    co2_intensity_max::Vector{Float64}=Float64[], # kg/MWh
    co2_offset_price::Float64=9999., # $/tonne CO2
    timeout::Float64=Inf, first_feasible::Bool=true,
    aspp::Bool=true, endog_risk::Bool=true, outfile::String="",
    check_dispatch_invyears::Vector{Int}=Int[], check_dispatch_voll::Real=NaN,
    unit_commitment::Bool=true, wacc::Float64=0.,
    cem_voll::Float64=NaN)

    if isnothing(ra_optimizer)
        ra_optimizer = optimizer
    end

    persist = length(outfile) > 0
    timeout += time()

    avg_annual_energies = [
        avg_annual_energy(sys, i) for i in eachindex(base_chronologies)]
    max_eues = max_neue .* avg_annual_energies .* 1e-6 # in avg annual powerunits_MWh

    ram_start = now()
    ram = AdequacyProblem(sys, ra_optimizer, samples=nsamples)
    ram_result = solve(ram)
    ram_end = now()

    println("NEUEs: ", neues(ram_result))
    println("LOLEs: ", ram_result.lole)

    aug_start = now()

    chronologies = if aspp
        [add_stressperiod(sys, invyear, chrono, ram_result,
                          skip_existing=skip_existing_stress_periods)
         for (invyear, chrono) in enumerate(base_chronologies)]
    else
        base_chronologies
    end

    aug_end = now()

    if persist
        store_start = now()
        con = DBInterface.connect(DuckDB.DB, outfile)
        store(con, sys, wacc)
        store_iteration(con, 0)
        store_iteration_step(con, 0, "adequacy", ram_start => ram_end)
        store(con, 0, ram_result)
        store_iteration_step(con, 0, "augmentation", aug_start => aug_end)
        store_end = now()
        store_iteration_step(con, 0, "persistence", store_start => store_end)
    end

    sys_built = nothing
    cem = nothing
    prev_cem = nothing
    n_iters = 0

    # Shouldn't we use initial RA results here? Right now they're only used for ASPP
    eue_estimator = [EUECuttingPlaneParams[] for i in eachindex(base_chronologies)]

    while (time() < timeout)

        n_iters += 1
        cem_start = now()

        cem = ExpansionProblem(sys, chronologies, eue_estimator, max_eues,
                               optimizer,
                               co2_intensity_max=co2_intensity_max,
                               co2_offset_price=co2_offset_price,
                               unit_commitment=unit_commitment,
                               wacc=wacc,
                               cem_voll=cem_voll)

        isnothing(prev_cem) || warmstart_builds!(cem, prev_cem)

        # println("Dispatch Recurrences:")
        # for (iy, seq) in enumerate(cem.dispatches)
        #     for (dy, dy_recc) in enumerate(seq.recurrences)
        #         println("InvYear ", iy, ", DispYear ", dy)
        #         for recc in dy_recc
        #             println("\t", recc.repetitions, " x ", recc.dispatch.period.name)
        #         end
        #     end
        # end

        solve!(cem)
        cem_end = now()

        ram_start = now()
        sys_built = SystemParams(cem)
        ram = AdequacyProblem(sys_built, ra_optimizer, samples=nsamples)
        ram_result = solve(ram)
        ram_end = now()

        cem_neues = neues_internal(cem)
        println("CEM NEUEs: ", cem_neues)

        ram_neues = neues(ram_result)
        println("RAM NEUEs: ", ram_neues)
        println("RAM LOLEs: ", ram_result.lole)

       any(cem_neues .> ram_neues .* (1 + neue_tol)) &&
           @error("CEM overestimated true EUE - potential EUE surface problem")

        is_adequate = all(
            neue(ram_result, i) <= max_neue * (1 + neue_tol)
            for i in eachindex(base_chronologies))

        aug_start = now()

        if aspp
            chronologies = [
                add_stressperiod(sys, invyear, chrono, ram_result,
                                 skip_existing=skip_existing_stress_periods)
                 for (invyear, chrono) in enumerate(chronologies)]
        end

        if endog_risk
            for i in eachindex(base_chronologies)
                push!(eue_estimator[i], EUECuttingPlaneParams(cem.builds, ram_result, i))
            end
        end

        aug_end = now()

        if persist

            store_start = now()

            store_iteration(con, n_iters)
            store_iteration_step(con, n_iters, "expansion", cem_start => cem_end)
            store_iteration_step(con, n_iters, "adequacy", ram_start => ram_end)
            store_iteration_step(con, n_iters, "augmentation", aug_start => aug_end)

            store(con, n_iters, cem.builds)

            for (i, dispatch) in enumerate(cem.dispatches)
                store(con, n_iters, i, dispatch, sys_built.times)
            end

            store(con, n_iters, ram_result)

            DBInterface.execute(con, "CHECKPOINT")

            store_end = now()
            store_iteration_step(con, n_iters, "persistence", store_start => store_end)
            DBInterface.execute(con, "CHECKPOINT")

        end

        prev_cem = cem

        first_feasible && is_adequate && break

        aspp || endog_risk || break

    end

    pcms = nothing

    if (aspp || endog_risk) && !isempty(check_dispatch_invyears)

        pcm_start = now()
        n_iters += 1
        persist && store_iteration(con, n_iters)

        for i in check_dispatch_invyears

            co2_limit = length(co2_intensity_max) > 0 ? co2_intensity_max[i] : NaN

            for dy in 1:n_dispatch_years(sys_built.times)

                yearchrono = fullchronologyperiods(sys_built, dy)

                pcm = DispatchProblem(
                    sys_built, i, yearchrono, optimizer;
                    co2_intensity_max=co2_limit,
                    co2_offset_price=co2_offset_price,
                    voll=check_dispatch_voll,
                    unit_commitment=false)

                solve!(pcm)

                if persist
                    store(con, n_iters, pcm.invyear, pcm.dispatch, pcm.system.times)
                    DBInterface.execute(con, "CHECKPOINT")
                end

            end

        end

        pcm_end = now()

        if persist
            store_iteration_step(con, n_iters, "dispatch", pcm_start => pcm_end)
            DBInterface.execute(con, "CHECKPOINT")
        end

    end

    return cem, ram_result, pcms

end

function add_stressperiod(
    sys::SystemParams, invyear::Int,
    times::DispatchProxyMappings, adequacy::AdequacyResult;
    skip_existing::Bool=false
)

    # Don't bother adding a stress period if there's no unserved energy
    adequacy.eue[invyear] < 1e-4 && return times

    # TODO: Investigate using adequacy.generation_dEUEs (or both)?
    day_eues = vec(sum(adequacy.eues[:, :, invyear], dims=1))
    og_new_day_idx = argmax(day_eues)

    new_day_idx = og_new_day_idx

    while already_included(new_day_idx, times.days)

        skip_existing && return times

        new_day_idx = new_day_idx > 1 ? new_day_idx - 1 : length(day_eues)

        if new_day_idx == og_new_day_idx
            @warn("No unmodeled stress periods left to add")
            return times
        end

    end

    year, dayofyear = year_dayofyear(new_day_idx, sys.times)
    name = "Y$year D$dayofyear"
    new_day = DispatchDay(name, new_day_idx, sys.times)
    println("Adding period: $name")

    new_days = [times.days; new_day]

    new_mappings = deepcopy(times.mappings)

    dy, ddoy = year_dayofyear(new_day_idx, sys.times)
    new_mappings[dy].mapping[ddoy] = length(new_days)

    return DispatchProxyMappings(new_days, new_mappings)

end

already_included(day_idx::Int, days::Vector{DispatchDay}) =
    any(d -> d.dispatchday_idx == day_idx, days)

end

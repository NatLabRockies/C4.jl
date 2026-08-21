import Statistics: mean

function sweep_iterate_elcc(
    sys::SystemParams, chronologies::Vector{DispatchProxyMappings},
    elcc_requirements::Matrix{Float64}, optimizer; ra_optimizer=nothing,
    elcc_neue_target=1.0, elcc_tol::Float64=.001, nsamples::Int=1000,
    co2_intensity_max::Vector{Float64}=Float64[], # kg/MWh
    co2_offset_price::Float64=9999., # $/tonne CO2
    unit_commitment::Bool=true, wacc::Float64=0., voll::Float64=9999.,
    outfile_prefix::String="")

    n_invyears = size(elcc_requirements, 1)
    n_sweeps = size(elcc_requirements, 2)

    n_invyears == length(chronologies) ||
        error("Mismatch between number of investment years and " *
              "ELCC targets matrix size")

    if isnothing(ra_optimizer)
        ra_optimizer = optimizer
    end

    persist = length(outfile_prefix) > 0

    avg_annual_energies = [
        avg_annual_energy(sys, i) for i in eachindex(chronologies)]

    neue_factors = avg_annual_energies .* 1e-6

    elcc_max_eues = elcc_neue_target * neue_factors * powerunits_MW

    ram_base_start = now()
    ram = AdequacyProblem(sys, ra_optimizer, samples=nsamples)
    elcc_base_guess = vec(mean(sys.demand, dims=(1,2)) * powerunits_MW)
    elcc_base_vals, ram_base_result = elccs(ram, elcc_base_guess, elcc_max_eues)
    ram_base_end = now()

    println("ELCCs: ", elcc_base_vals)
    println("NEUEs: ", neues(ram_base_result))
    println("LOLEs: ", ram_base_result.lole)

    elcc_planes = [ELCCCuttingPlaneParams[] for _ in eachindex(chronologies)]

    for elcc_reqs in eachcol(elcc_requirements)

        println("Expanding with ELCC requirement = ", elcc_reqs)
        println(length(first(elcc_planes)), " ELCC planes already available")

        sys_built = nothing
        cem = nothing
        ram_result = nothing

        elcc_params = ELCCSurfaceParameters.(
            elcc_reqs ./ powerunits_MW, elcc_planes)

        if persist
            elccs_label = join(round.(Int, elcc_reqs), "_")
            req_outfile = "$(outfile_prefix)_$(elccs_label).db"
            store_start = now()
            con = DBInterface.connect(DuckDB.DB, req_outfile)
            store(con, sys, wacc)
            store_iteration(con, 0)
            store_iteration_step(con, 0, "adequacy", ram_base_start => ram_base_end)
            store(con, 0, ram_base_result)
            store_end = now()
            store_iteration_step(con, 0, "persistence", store_start => store_end)
        end

        n_iters = 0
        is_adequate = false

        while !is_adequate

            n_iters += 1

            cem_start = now()

            cem = ExpansionProblem(sys, chronologies, elcc_params, optimizer,
                co2_intensity_max=co2_intensity_max,
                co2_offset_price=co2_offset_price,
                unit_commitment=unit_commitment,
                wacc=wacc, cem_voll=voll)

            solve!(cem)

            cem_end = now()

            ram_start = now()
            sys_built = SystemParams(cem)
            ram = AdequacyProblem(sys_built, ra_optimizer, samples=nsamples)
            elcc_vals, ram_result = elccs(ram, elcc_reqs, elcc_max_eues)
            ram_end = now()

            cem_elccs = elccs_internal(cem) * powerunits_MW
            println("CEM ELCCs: ", cem_elccs)
            println("RAM ELCCs: ", elcc_vals)
            println("NEUEs: ", neues(ram_result))
            println("LOLEs: ", ram_result.lole)

           any(cem_elccs .< elcc_vals * (1 - elcc_tol)) &&
               @error("CEM underestimated true ELCC - potential ELCC surface problem")

           is_adequate = all(elcc_vals .>= elcc_reqs * (1- elcc_tol))

            aug_start = now()
            for i in eachindex(chronologies)
                push!(elcc_planes[i], ELCCCuttingPlaneParams(
                    cem.builds, elcc_vals[i]/powerunits_MW, ram_result, i))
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

        end

        display(sys_built)
        println("Capex: ", value(capex(cem)))
        println("Opex: ", value(opex(cem)))
        println("System Cost: ", value(cost(cem)))
        println("System LCOE: ", value(lcoe(cem)))

    end

end

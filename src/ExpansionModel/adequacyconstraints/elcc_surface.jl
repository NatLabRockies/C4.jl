struct ThermalELCCIncrease

    nameplate::Float64
    dELCC::Float64

    function ThermalELCCIncrease(
        build::ThermalExpansion, gen_dEUEs::Matrix{Float64},
        perfect_dEUE::Float64, i::Int)

        n_days = size(gen_dEUEs, 2)

        dEUE = sum(gen_dEUEs[h, d] * availability(build.params, i, d, h)
                    for h in 1:N_HOURS_IN_DAY, d in 1:n_days)

        nameplate = value(nameplatecapacity(build, i))

        return new(nameplate, dEUE / perfect_dEUE)

    end

end

elcc_adjustment(riskparams::ThermalELCCIncrease, build::ThermalExpansion, i::Int) =
    riskparams.dELCC * (nameplatecapacity(build, i) - riskparams.nameplate)

struct VariableSiteELCCIncrease

    nameplate::Float64
    dELCC::Float64

    function VariableSiteELCCIncrease(
        build::VariableSiteExpansion, gen_dEUEs::Matrix{Float64},
        perfect_dEUE::Float64, i::Int)

        n_days = size(gen_dEUEs, 2)

        dEUE = sum(gen_dEUEs[h, d] * availability(build, i, d, h)
                    for h in 1:N_HOURS_IN_DAY, d in 1:n_days)

        nameplate = value(nameplatecapacity(build, i))

        return new(nameplate, dEUE / perfect_dEUE)

    end

end

elcc_adjustment(
    riskparams::VariableSiteELCCIncrease, build::VariableSiteExpansion, i::Int) =
    riskparams.dELCC * (nameplatecapacity(build, i) - riskparams.nameplate)

struct VariableELCCIncrease

    sites::Vector{VariableSiteELCCIncrease}

    function VariableELCCIncrease(build::VariableExpansion, gen_dEUEs::Matrix{Float64}, perfect_dEUE::Float64, i::Int)

        sites = [VariableSiteELCCIncrease(site, gen_dEUEs, perfect_dEUE, i)
                 for site in build.sites]

        return new(sites)

    end

end

elcc_adjustment(riskparams::VariableELCCIncrease, build::VariableExpansion, i::Int) =
    sum(elcc_adjustment(rp_site, b_site, i)
        for (rp_site, b_site) in zip(riskparams.sites, build.sites); init=0)

struct StorageELCCIncrease

    nameplate_power::Float64
    dELCC_power::Float64

    function StorageELCCIncrease(
        build::StorageExpansion, power_dEUE::Float64, energy_dEUE::Float64,
        perfect_dEUE::Float64, i::Int)

        dEUE = power_dEUE + duration(build) * energy_dEUE

        return new(value(maxpower(build, i)), dEUE/perfect_dEUE)

    end

end

elcc_adjustment(riskparams::StorageELCCIncrease, build::StorageExpansion, i::Int) =
        riskparams.dELCC_power * (maxpower(build, i) - riskparams.nameplate_power)

struct ELCCCuttingPlaneParams

    base_elcc::Float64

    thermaltechs::Vector{ThermalELCCIncrease}
    variabletechs::Vector{VariableELCCIncrease}
    storagetechs::Vector{StorageELCCIncrease}

    function ELCCCuttingPlaneParams(
        builds::SystemExpansion, base_elcc::Float64, adequacy::AdequacyResult, invyear::Int)

        # Note these have been pre-divided by the number of dispatch years,
        # so that later summation produces the proper annual average values
        gen_dEUEs = adequacy.generation_dEUEs[:, :, invyear]
        perfect_dEUE = sum(gen_dEUEs)

        stor_power_dEUEs = adequacy.storage_power_dEUEs[:, invyear]
        stor_energy_dEUEs = adequacy.storage_energy_dEUEs[:, invyear]

        thermaltechs = [
            ThermalELCCIncrease(build, gen_dEUEs, perfect_dEUE, invyear)
            for build in builds.thermaltechs]

        variabletechs = [
            VariableELCCIncrease(build, gen_dEUEs, perfect_dEUE, invyear)
            for build in builds.variabletechs]

        storagetechs = [
            StorageELCCIncrease(build, power_dEUE, energy_dEUE, perfect_dEUE, invyear)
            for (build, power_dEUE, energy_dEUE)
            in zip(builds.storagetechs, stor_power_dEUEs, stor_energy_dEUEs)]

        return new(base_elcc, thermaltechs, variabletechs, storagetechs)

    end

end

function elcc_estimate(
    params::ELCCCuttingPlaneParams, builds::SystemExpansion, invyear::Int)

    elcc_estimate = params.base_elcc

    elcc_estimate += sum(elcc_adjustment(riskparams, build, invyear)
        for (riskparams, build) in zip(params.thermaltechs, builds.thermaltechs);
        init=0
    )

    elcc_estimate += sum(elcc_adjustment(riskparams, build, invyear)
        for (riskparams, build) in zip(params.variabletechs, builds.variabletechs);
        init=0
    )

    elcc_estimate += sum(elcc_adjustment(riskparams, build, invyear)
        for (riskparams, build) in zip(params.storagetechs, builds.storagetechs);
        init=0
    )

    return elcc_estimate

end

struct ELCCSurfaceConstraints <: AdequacyConstraints

    elcc_params::Vector{ELCCCuttingPlaneParams}

    elcc::JuMP.VariableRef
    elcc_min::JuMP_GreaterThanConstraintRef

    elcc_estimators::Vector{JuMP_ExpressionRef}
    elcc_cuttingplanes::Vector{JuMP_LessThanConstraintRef}

end

elcc_internal(constrs::ELCCSurfaceConstraints) =
    minimum(value(elcc_est) for elcc_est in constrs.elcc_estimators; init=Inf)

mutable struct ELCCSurfaceParameters <: AdequacyParameters

    elcc_min::Float64 # in powerunits_MW
    planes::Vector{ELCCCuttingPlaneParams}

    function ELCCSurfaceParameters(
        elcc_min::Float64,
        planes::Vector{ELCCCuttingPlaneParams}=ELCCCuttingPlaneParams[])

        return new(elcc_min, planes)

    end

end

function adequacy_constraints(
    m::JuMP.Model, builds::SystemExpansion,
    invyear::Int, elcc_params::ELCCSurfaceParameters)

    n_planes = length(elcc_params.planes)

    elcc = @variable(m, lower_bound = 0, base_name="elcc[$invyear]")
    elcc_min = @constraint(m, elcc >= elcc_params.elcc_min, base_name="elcc_min[$invyear]")
    elcc_estimators = [elcc_estimate(plane, builds, invyear)
                       for plane in elcc_params.planes]

    elcc_cuttingplanes = @constraint(m, [p in 1:n_planes],
        elcc <= elcc_estimators[p], base_name="elcc_cuttingplane[$invyear]")

    return ELCCSurfaceConstraints(
        elcc_params.planes, elcc, elcc_min, elcc_estimators, elcc_cuttingplanes)

end

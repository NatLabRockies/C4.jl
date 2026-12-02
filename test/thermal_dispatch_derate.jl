# Deterministic (ambient-temperature) derates cap thermal dispatch at unit_size * rating.
# Uses the thermal_demo system (one 110 MW unit, min_gen 50 MW) with its rating edited in memory;
# rating is a DispatchDataArray indexed [hour, day, investment year].
@testset "Thermal Dispatch Derates" begin

voll = 9999.
thermal_dispatch(pcm, d) = value.(pcm.dispatch.dispatches[d].thermaltechs[1].dispatch)
derated_sys(f!) = (s = SystemParams("Data/thermal_demo"); f!(s.thermaltechs_existing[1].rating); s)

# Reference: no derate, no UC (thermal dispatch = residual load up to 110 MW)
sys = SystemParams("Data/thermal_demo")
ref = DispatchProblem(sys, 1, fullchronologyperiods(sys), optimizer, voll=voll, unit_commitment=false)
solve!(ref)
ref_d = [thermal_dispatch(ref, d) for d in 1:2]

@testset "Without Unit Commitment" begin
    # 0.5 in day 1 hours 1-12 only: also checks the [hour, day, year] indexing
    sys = derated_sys(r -> (r[1:12, 1, 1] .= 0.5))
    cap = [[h <= 12 ? 55. : 110. for h in 1:24], fill(110., 24)] ./ powerunits_MW
    pcm = DispatchProblem(sys, 1, fullchronologyperiods(sys), optimizer, voll=voll, unit_commitment=false)
    solve!(pcm)
    # (the 25 MW/h ramp limit couples the hours of a day, so day 1 is not simply min(ref, cap))
    for d in 1:2
        @test all(thermal_dispatch(pcm, d) .<= cap[d] .+ 1e-6)
    end
    @test maximum(ref_d[1][1:12]) > 0.55                              # the cap binds...
    @test maximum(thermal_dispatch(pcm, 1)[1:12]) ≈ 0.55               # ...in hours 1-12 of day 1
    @test thermal_dispatch(pcm, 2) ≈ ref_d[2]                          # day 2 not derated
    @test sum(value.(pcm.dispatch.dispatches[1].unserved_energy)) >
          sum(value.(ref.dispatch.dispatches[1].unserved_energy)) + 0.5   # derate -> unserved energy
    @test value(cost(pcm)) > value(cost(ref))
end

@testset "With Unit Commitment" begin
    # rating 0.8 everywhere: 88 MW rated, min_gen 50 MW unchanged
    sys = derated_sys(r -> (r .= 0.8))
    pcm = DispatchProblem(sys, 1, fullchronologyperiods(sys), optimizer, voll=voll, unit_commitment=true)
    solve!(pcm)
    @test string(termination_status(pcm.model)) == "OPTIMAL"
    for d in 1:2
        disp = thermal_dispatch(pcm, d)
        on = value.(pcm.dispatch.dispatches[d].thermaltechs[1].units_committed)
        @test all(disp .<= 88/powerunits_MW .* on .+ 1e-6)
        @test all(disp .>= 50/powerunits_MW .* on .- 1e-6)
    end
end

@testset "Derate below min_gen (min_gen capped at rated output)" begin
    # rating 0.4: 44 MW rated < 50 MW min_gen. Uncapped, the unit could never be committed.
    sys = derated_sys(r -> (r .= 0.4))
    pcm = DispatchProblem(sys, 1, fullchronologyperiods(sys), optimizer, voll=voll, unit_commitment=true)
    solve!(pcm)
    @test string(termination_status(pcm.model)) == "OPTIMAL"
    disp = vcat(thermal_dispatch(pcm, 1), thermal_dispatch(pcm, 2))
    on = vcat([value.(pcm.dispatch.dispatches[d].thermaltechs[1].units_committed) for d in 1:2]...)
    @test sum(on) > 0                                   # the unit still runs
    @test all(abs.(disp .- 44/powerunits_MW .* on) .< 1e-6)   # min = max = 44 MW when on
end

end

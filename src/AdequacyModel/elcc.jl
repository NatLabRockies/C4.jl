function elccs(
    prob::AdequacyProblem,
    elcc_initial_guesses::AbstractVector{Float64},
    eue_criteria::AbstractVector{Float64})

    n_invyears = n_investment_years(prob.sys.times)

    length(elcc_initial_guesses) == n_invyears ||
        error("ELCC initial guess count must match investment year count")

    length(eue_criteria) == n_invyears ||
        error("EUE criteria count must match investment year count")

    base_result = solve(prob)

    elccs = [elcc_invyear(prob, invyear, elcc_initial_guess, eue_criterion)
             for (invyear, (elcc_initial_guess, eue_criterion))
             in enumerate(zip(elcc_initial_guesses, eue_criteria))]

    return elccs, base_result

end

function elcc_invyear(
    prob::AdequacyProblem, invyear::Int,
    elcc_initial_guess::Float64, eue_criterion::Float64)

    elcc_prob = deepcopy(prob)

    demand = elcc_initial_guess

    while true

        elcc_prob.sys.demand .= demand / powerunits_MW
        elcc_result = solve_invyear(elcc_prob, invyear)

        eue_mean, eue_stderr = eue_estimate(elcc_prob, elcc_result)

        if iszero(eue_mean)
            demand *= 1.1
            continue
        end

        eue_diff = eue_mean - eue_criterion

        # Stop when eue estimate within 1 stderr of criterion
        abs(eue_diff) < eue_stderr && break

        dEUE_firm = deue_firm(elcc_result)
        demand -= eue_diff / dEUE_firm

    end

    return demand

end

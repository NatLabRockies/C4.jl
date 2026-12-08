# Input Data Format

C4's data model represents power system resources in three broad classes: _variable_ generating units, _thermal_ generating units, and _storage_ units. Within these classes, it futher differentiates between _candidate_ resources (which require both capital investment and operating data) and _existing_ resources (which only require operating data). Finally, these broad classes are populated by individual _technologies_. Certain technologies may be defined at a more granular level by multiple different _sites_. Data are specified in relation to a specific technology or technology-specific site.

Site and technology properties are represented in one of three ways based on their evolution (or not) across time. Some properties are _static_, meaning they don't change across time, and are defined directly in relation to a technology or site. Other properties change across investment periods, but are static across operating periods within that investment period. Finally, some properties change across operating periods (i.e. hourly).

## Static properties

C4 systems are stored on-disk by a hierarchical directory structure of tabular data represented as CSV files. Static properties are defined in the `tech.csv` and `site.csv` files corresponding to _existing_ or _candidate_ _variable_, _thermal_, and _storage_ resources. Each row of these files describes a different tech or site and each column defines a different static parameter. For example, the contents of `/storage/existing/techs.csv` might be:

|       tech         | category | duration | roundtrip_efficiency |
|:------------------:|:--------:|:--------:|:--------------------:|
|Lithium Ion Battery | Battery  |    4     |            1.0       |

While the contents of `/storage/existing/sites.csv` might be

|       tech         | site           |
|:------------------:|:--------------:|
|Lithium Ion Battery | Battery Site A |

(While existing storage technologies are subdivided by sites, these sites have
no static properties, so `sites.csv` only serves to define and label the sites,
not provide any properties associated with them. Other technologies may have site-specific static properties defined in their corresponding files.)

## Properties varying by investment period

Properties that vary across investment periods are defined in separate files, with each row corresponding to a different investment period and each column corresponding to a specific technology or site. For example, if `Battery Site A` defined above will have a 20 MW capacity in 2030 and is already planned to expand to 30 MW in 2050, `/storage/existing/site_capacity.csv` might contain:

|investment_year|Battery Site A|
|:-------------:|:------------:|
|    2030       |      20      |
|    2050       |      30      |

## Properties varying by operating period
Properties that vary across operating periods are defined similarly, although the rows of these files are indexed jointly on multiple columns: `investment_year`, `dispatch_year`, `day`, and `hour`. For example, `/variable/candidate/site_availability.csv` might contain:

|investment_year|dispatch_year|day  |hour|New Wind|New Solar PV|
|:-------------:|:-----------:|:---:|:--:|:------:|:----------:|
|     2030      |      1      | 1   | 1  |   0.5  |     0.0    |
|     2030      |      1      | 1   | 2  |   0.6  |     0.0    |
|     2030      |      1      | 1   | 3  |   0.7  |     0.0    |
|     2030      |      1      | 1   | 4  |   0.8  |     0.0    |
|     2030      |      1      | 1   | 5  |   0.7  |     0.1    |
|     2030      |      1      | 1   | 6  |   0.6  |     0.2    |
|               |             | ... |    |        |            |
|     2050      |      5      | 365 | 18 |   0.2  |     0.6    |
|     2050      |      5      | 365 | 19 |   0.3  |     0.3    |
|     2050      |      5      | 365 | 20 |   0.4  |     0.1    |
|     2050      |      5      | 365 | 21 |   0.5  |     0.0    |
|     2050      |      5      | 365 | 22 |   0.6  |     0.0    |
|     2050      |      5      | 365 | 23 |   0.7  |     0.0    |
|     2050      |      5      | 365 | 24 |   0.6  |     0.0    |

In this example, there might be 5 years of dispatch data, each spanning 365
days, for each investment year. The number of dispatch years, and numbers of
days in a given dispatch year, is expected to match across all investment years.

## Full input data specification

The full set of files required to specify a C4 system, including the static property columns required inside `sites.csv` and `techs.csv` files, are described below. The expected units are provided in `[square brackets]`. When units are not provided, they represent a unitless numeric quantity (usually fractional).

```@raw html
<div id="datatree">
<ul><li id="datatree-root">/<ul>
    <li class="file">
        demand.csv
        <span class="op-periods">operating periods</span>
        <span class="units">MW</span>
    </li>
    <li class="folder">
        fuel
        <ul>
            <li class="file">
                fuels.csv
                <ul>
                    <li class="id">fuel <span class="units">text id</span></li>
                    <li>co2_factor <span class="units">kg/MMBtu</span></li>
                </ul>
            </li>
            <li class="file">
                fuel_cost.csv
                <span class="inv-periods">investment periods</span>
                <span class="units">$/MMBtu</span>
            </li>
        </ul>
    </li>
    <li class="folder">
        thermal
        <ul>
            <li class="folder">
                existing
                <ul>
                    <li class="file">
                        techs.csv
                        <ul>
                            <li class="id">tech <span class="units">text id</span></li>
                            <li>category <span class="units">text</span></li>
                            <li>fuel <span class="units">fuel id</span></li>
                            <li>heat_rate <span class="units">MMBtu/MWh</span></li>
                            <li>startup_heat <span class="units">MMBtu/start</span></li>
                            <li>unit_size <span class="units">MW/unit</span></li>
                            <li>min_gen <span class="units">MW/unit</span></li>
                            <li>max_ramp <span class="units">MW/h/unit</span></li>
                            <li>min_uptime <span class="units">h</span></li>
                            <li>min_downtime <span class="units">h</span></li>
                        </ul>
                    <li class="file">
                        tech_rating.csv
                        <span class="op-periods">operating periods</span>
                    </li>
                    <li class="file">
                        tech_cost_fom.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MW/year</span>
                    </li>
                    <li class="file">
                        tech_cost_vom.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MWh</span>
                    </li>
                    <li class="file">
                        sites.csv
                        <ul>
                            <li>tech <span class="units">tech id</span></li>
                            <li class="id">site <span class="units">text id</span></li>
                        </ul>
                    <li class="file">
                        site_units.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">units</span>
                    </li>
                    <li class="file">
                        site_mttf.csv
                        <span class="op-periods">operating periods</span>
                        <span class="units">hours</span>
                    </li>
                    <li class="file">
                        site_mttr.csv
                        <span class="op-periods">operating periods</span>
                        <span class="units">hours</span>
                    </li>
                </ul>
            </li>
            <li class="folder">
                candidate
                <ul>
                    <li class="file">
                        techs.csv
                        <ul>
                            <li class="id">tech <span class="units">text id</span></li>
                            <li>category <span class="units">text</span></li>
                            <li>fuel <span class="units">fuel id</span></li>
                            <li>heat_rate <span class="units">MMBtu/MWh</span></li>
                            <li>startup_heat <span class="units">MMBtu/start</span></li>
                            <li>unit_size <span class="units">MW/unit</span></li>
                            <li>min_gen <span class="units">MW/unit</span></li>
                            <li>max_ramp <span class="units">MW/h/unit</span></li>
                            <li>min_uptime <span class="units">h</span></li>
                            <li>min_downtime <span class="units">h</span></li>
                            <li>capital_recovery_period <span class="units">years</span></li>
                        </ul>
                    <li class="file">
                        tech_max_units.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">units/year</span>
                    </li>
                    <li class="file">
                        tech_rating.csv
                        <span class="op-periods">operating periods</span>
                    </li>
                    <li class="file">
                        tech_mttf.csv
                        <span class="op-periods">operating periods</span>
                        <span class="units">hours</span>
                    </li>
                    <li class="file">
                        tech_mttr.csv
                        <span class="op-periods">operating periods</span>
                        <span class="units">hours</span>
                    </li>
                    <li class="file">
                        tech_cost_capital.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MW</span>
                    </li>
                    <li class="file">
                        tech_cost_fom.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MW/year</span>
                    </li>
                    <li class="file">
                        tech_cost_vom.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MWh</span>
                    </li>
                </ul>
            </li>
        </ul>
    </li>
    <li class="folder">
        variable
        <ul>
            <li class="folder">
                existing
                <ul>
                    <li class="file">
                        techs.csv
                        <ul>
                            <li class="id">tech <span class="units">text id</span></li>
                            <li>category <span class="units">text</span></li>
                        </ul>
                    <li class="file">
                        tech_cost_fom.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MW/year</span>
                    </li>
                    <li class="file">
                        tech_cost_vom.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MWh</span>
                    </li>
                    <li class="file">
                        sites.csv
                        <ul>
                            <li>tech <span class="units">tech id</span></li>
                            <li class="id">site <span class="units">text id</span></li>
                        </ul>
                    <li class="file">
                        site_availability.csv
                        <span class="op-periods">operating periods</span>
                    </li>
                    <li class="file">
                        site_capacity.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">MW</span>
                    </li>
                </ul>
            </li>
            <li class="folder">
                candidate
                <ul>
                    <li class="file">
                        techs.csv
                        <ul>
                            <li class="id">tech <span class="units">text id</span></li>
                            <li>category <span class="units">text</span></li>
                            <li>capital_recovery_period <span class="units">years</span></li>
                        </ul>
                    <li class="file">
                        tech_cost_capital.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MW</span>
                    </li>
                    <li class="file">
                        tech_cost_fom.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MW/year</span>
                    </li>
                    <li class="file">
                        tech_cost_vom.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MWh</span>
                    </li>
                    <li class="file">
                        sites.csv
                        <ul>
                            <li>tech <span class="units">tech id</span></li>
                            <li class="id">site <span class="units">text id</span></li>
                        </ul>
                    <li class="file">
                        site_availability.csv
                        <span class="op-periods">operating periods</span>
                    </li>
                    <li class="file">
                        site_capacity_max.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">MW/year</span>
                    </li>
                </ul>
            </li>
        </ul>
    </li>
    <li class="folder">
        storage
        <ul>
            <li class="folder">
                existing
                <ul>
                    <li class="file">
                        techs.csv
                        <ul>
                            <li class="id">tech <span class="units">text id</span></li>
                            <li>category <span class="units">text</span></li>
                            <li>duration <span class="units">hours</span></li>
                            <li>roundtrip_efficiency</li>
                        </ul>
                    <li class="file">
                        tech_cost_fom_power.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MW/year</span>
                    </li>
                    <li class="file">
                        tech_cost_fom_energy.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MWh/year</span>
                    </li>
                    <li class="file">
                        tech_cost_vom.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MWh</span>
                    </li>
                    <li class="file">
                        sites.csv
                        <ul>
                            <li>tech <span class="units">tech id</span></li>
                            <li class="id">site <span class="units">text id</span></li>
                        </ul>
                    <li class="file">
                        site_capacity.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">MW</span>
                    </li>
                </ul>
            </li>
            <li class="folder">
                candidate
                <ul>
                    <li class="file">
                        techs.csv
                        <ul>
                            <li class="id">tech <span class="units">text id</span></li>
                            <li>category <span class="units">text</span></li>
                            <li>roundtrip_efficiency</li>
                            <li>capital_recovery_period <span class="units">years</span></li>
                            <li>duration_min <span class="units">hours</span></li>
                            <li>duration_max <span class="units">hours</span></li>
                        </ul>
                    <li class="file">
                        tech_cost_capital_power.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MW</span>
                    </li>
                    <li class="file">
                        tech_cost_capital_energy.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MWh</span>
                    </li>
                    <li class="file">
                        tech_cost_fom_power.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MW/year</span>
                    </li>
                    <li class="file">
                        tech_cost_fom_energy.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MWh/year</span>
                    </li>
                    <li class="file">
                        tech_cost_vom.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">$/MWh</span>
                    </li>
                    <li class="file">
                        tech_power_max.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">MW/year</span>
                    </li>
                    <li class="file">
                        tech_energy_max.csv
                        <span class="inv-periods">investment periods</span>
                        <span class="units">MWh/year</span>
                    </li>
                </ul>
            </li>
        </ul>
    </li>
</ul>
</div>
```

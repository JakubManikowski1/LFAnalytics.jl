export price_volume_mix

_pvm_zero() = big(0)//big(1)

function _pvm_effects(; volume=_pvm_zero(), mix=_pvm_zero(), price=_pvm_zero(),
                       entry=_pvm_zero(), exit=_pvm_zero(), unattributed=_pvm_zero())
    return (; volume_effect_minor=volume,mix_effect_minor=mix,price_effect_minor=price,
        entry_effect_minor=entry,exit_effect_minor=exit,unattributed_effect_minor=unattributed)
end

_pvm_missing_effects() = _pvm_effects(;volume=missing,mix=missing,price=missing,
    entry=missing,exit=missing,unattributed=missing)

# Minor currency units per physical quantity unit (not per scaled tick).
function _pvm_unit_price(revenue,quantity,factor)
    return ismissing(revenue) || ismissing(quantity) || revenue<0 || quantity<=0 ?
        missing : (revenue*factor)//quantity
end

function _pvm_classify(r0,q0,r1,q1)
    (q0<0 || q1<0) && return (:unattributed,:negative_quantity)
    (r0<0 || r1<0) && return (:unattributed,:negative_revenue)
    ((q0==0 && r0!=0) || (q1==0 && r1!=0)) &&
        return (:unattributed,:revenue_without_quantity)
    q0>0 && q1>0 && return (:comparable,:ok)
    q1>0 && return (:entry,:activity_started)
    q0>0 && return (:exit,:activity_ceased)
    return (:inactive,:zero_activity)
end

function _pvm_product(g,ri,qi,factor,complete)
    revenue,quantity = g.measures[ri],g.measures[qi]
    r0,q0 = revenue.previous.amount,quantity.previous.amount
    r1,q1 = revenue.current.amount,quantity.current.amount
    status,reason = complete ? _pvm_classify(r0,q0,r1,q1) :
        (:incomplete,:incomplete_inputs)
    return (; g.key,revenue,quantity,status,reason,
        previous_unit_price=_pvm_unit_price(r0,q0,factor),
        current_unit_price=_pvm_unit_price(r1,q1,factor))
end

function _pvm_product_effects(p,cohort,factor)
    p.status==:incomplete && return _pvm_missing_effects()
    delta = p.revenue.delta_amount
    p.status==:entry && return _pvm_effects(;entry=delta//big(1))
    p.status==:exit && return _pvm_effects(;exit=delta//big(1))
    p.status==:unattributed && return _pvm_effects(;unattributed=delta//big(1))
    p.status==:inactive && return _pvm_effects()

    q0,q1 = p.quantity.previous.amount,p.quantity.current.amount
    Q0,Q1 = cohort.previous_quantity,cohort.current_quantity
    share = q0//Q0
    p0,p1 = p.previous_unit_price,p.current_unit_price
    # Fixed baseline prices; volume precedes mix, price is applied last.
    return _pvm_effects(
        volume=p0*(Q1-Q0)*share/factor,
        mix=p0*(q1-Q1*share)/factor,
        price=(p1-p0)*q1/factor)
end

function _pvm_cohort(products,complete)
    complete || return (; product_count=missing,previous_quantity=missing,current_quantity=missing)
    comparable = [p for p in products if p.status==:comparable]
    return (; product_count=length(comparable),
        previous_quantity=sum((p.quantity.previous.amount for p in comparable);init=big(0)),
        current_quantity=sum((p.quantity.current.amount for p in comparable);init=big(0)))
end

function _pvm_bridge(products,revenue,complete)
    if !complete
        return (; status=:incomplete_inputs,effects=_pvm_missing_effects(),
            revenue_delta_minor=revenue.delta_amount,residual_minor=missing,
            reconciliation=:not_available)
    end
    fields = keys(_pvm_effects())
    totals = NamedTuple{fields}(Tuple(sum((getproperty(p.effects,k) for p in products);
        init=_pvm_zero()) for k in fields))
    for p in products
        sum(values(p.effects);init=_pvm_zero())==p.revenue.delta_amount ||
            error("Price–Volume–Mix product reconciliation failed")
    end
    residual = revenue.delta_amount-sum(values(totals);init=_pvm_zero())
    iszero(residual) || error("Price–Volume–Mix selected reconciliation failed")
    status = any(p->p.status==:unattributed,products) ? :reconciled_with_unattributed :
        any(p->p.status==:comparable,products) ? :ok : :no_comparable_products
    return (; status,effects=totals,revenue_delta_minor=revenue.delta_amount,
        residual_minor=residual,reconciliation=:matched)
end

"""
    price_volume_mix(current_facts, previous_facts, dimensions,
        current_revenue, current_quantity, previous_revenue, previous_quantity;
        group_by, filters=[])

Exact descriptive revenue bridge at one explicit product leaf hierarchy level.
Caller establishes comparable entity, periods, revenue/quantity basis, common
physical quantity unit, product identities and allocation across both sources.
Measure IDs, units, scales, coverage and full-source controls are checked by
multidimensional_variance before selection. No currency or quantity conversion.

Realized unit prices use complete nonnegative revenue and positive net
quantity, in minor currency units per physical quantity unit. Missing or zero
quantities never acquire a price. All effects are missing if either measure
is incomplete in either snapshot. With complete coverage, continuing products
with positive net quantities and nonnegative net revenue define the comparable
cohort. Its volume effect uses baseline shares/prices, mix uses current total
quantity and baseline prices, price uses current quantities. New and ceased
activity are separate signed effects; negative net values and revenue without
quantity remain explicitly unattributed. All effect amounts are exact
Rational{BigInt} minor currency units, reconciled independently to the
selected revenue delta. No causal inference or price/quantity estimation.
"""
function price_volume_mix(current_facts::AbstractVector{DimensionFact},
                          previous_facts::AbstractVector{DimensionFact},
                          dimensions::AbstractVector{DimensionHierarchy},
                          current_revenue::DimensionMeasure,current_quantity::DimensionMeasure,
                          previous_revenue::DimensionMeasure,previous_quantity::DimensionMeasure;
                          group_by::AbstractVector,
                          filters::AbstractVector{DimensionFilter}=DimensionFilter[])
    length(group_by)==1 || throw(ArgumentError("PVM requires one product leaf grouping"))
    (current_revenue.measure_id,current_quantity.measure_id)==
        (previous_revenue.measure_id,previous_quantity.measure_id) ||
        throw(ArgumentError("Revenue and quantity roles must match across snapshots"))
    currency = _dimension_currency(current_revenue.unit_id)
    comparison = multidimensional_variance(current_facts,previous_facts,dimensions,
        [current_revenue,current_quantity],[previous_revenue,previous_quantity];group_by,filters)
    grain = only(comparison.group_by)
    dimension = only(d for d in dimensions if d.dimension_id==grain.dimension_id)
    grain.level_id==first(dimension.levels) ||
        throw(ArgumentError("PVM requires the product leaf level"))

    ri = findfirst(m->m.measure_id==current_revenue.measure_id,comparison.measures)
    qi = findfirst(m->m.measure_id==current_quantity.measure_id,comparison.measures)
    revenue,quantity = comparison.measures[ri],comparison.measures[qi]
    complete = !ismissing(revenue.selected.delta_amount) && !ismissing(quantity.selected.delta_amount)
    factor = big(10)^quantity.scale
    products = [_pvm_product(g,ri,qi,factor,complete) for g in comparison.groups]
    cohort = _pvm_cohort(products,complete)
    products = [(; p...,effects=_pvm_product_effects(p,cohort,factor)) for p in products]
    bridge = _pvm_bridge(products,revenue.selected,complete)
    return (; currency,scale=revenue.scale,quantity_unit_id=quantity.unit_id,
        quantity_scale=quantity.scale,revenue_measure_id=revenue.measure_id,
        quantity_measure_id=quantity.measure_id,
        convention=:baseline_volume_then_mix_then_current_quantity_price,
        cohort,bridge,products,comparison)
end

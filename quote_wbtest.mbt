///|
fn example_job() -> Job {
  {
    id: "A", area_mm2: 100000.0, thickness_mm: 1.0, density_kg_m3: 8000.0,
    quantity: 10, utilization_pct: 80.0, material_yuan_per_kg: 10.0,
    cut_length_mm: 600.0, cut_speed_mm_min: 1200.0,
    pierce_count: 2, pierce_seconds: 3.0, laser_yuan_per_hour: 120.0,
    bends: 2, bend_seconds: 15.0, brake_yuan_per_hour: 60.0,
    consumables_yuan_per_piece: 0.5,
  }
}

///|
test "cost categories reconcile and use correct units" {
  guard quote(example_job()) is Ok(q) else { abort("example must succeed") }
  assert_eq(q.net_kg, 8.0)
  assert_eq(q.purchased_kg, 10.0)
  assert_eq(q.laser_minutes, 6.0)
  assert_eq(q.brake_minutes, 5.0)
  assert_eq(q.material_cents, 10000L)
  assert_eq(q.laser_cents, 1200L)
  assert_eq(q.brake_cents, 500L)
  assert_eq(q.consumables_cents, 500L)
  assert_eq(q.subtotal_cents, 12200L)
}

///|
test "gross margin not markup; setup counted once" {
  let a = example_job()
  let b = { ..a, id: "B" }
  guard quote_order({jobs: [a,b], setup_yuan: 6.0, overhead_pct: 10.0, margin_pct: 20.0}) is Ok(q) else { abort("order must succeed") }
  assert_eq(q.setup_cents, 600L)
  assert_eq(q.overhead_cents, 2500L)
  assert_eq(q.total_cost_cents, 27500L)
  assert_eq(q.sale_price_cents, 34375L)
}

///|
test "reject bad range, non-finite values and duplicate line" {
  let j = example_job()
  assert_true(quote({ ..j, quantity: 0 }) is Err(_))
  assert_true(quote({ ..j, utilization_pct: 0.0 }) is Err(_))
  assert_true(quote({ ..j, cut_speed_mm_min: 0.0 }) is Err(_))
  assert_true(quote({ ..j, thickness_mm: -1.0 }) is Err(_))
  assert_true(quote({ ..j, area_mm2: 0.0 / 0.0 }) is Err(_))
  assert_true(quote_order({ jobs: [j,j], setup_yuan: 0.0, overhead_pct: 0.0, margin_pct: 0.0 }) is Err(_))
  assert_true(quote_order({ jobs: [j], setup_yuan: 0.0, overhead_pct: 0.0, margin_pct: 100.0 }) is Err(_))
}

///|
test "JSON boundary rejects missing fields" {
  assert_true(quote_one_json("{}").contains("error"))
  assert_true(quote_batch_json("badjson").contains("error"))
}

///|
test "no cutting nor bending costs for material-only line" {
  let j = { ..example_job(), cut_length_mm: 0.0, pierce_count: 0, bends: 0 }
  guard quote(j) is Ok(q) else { abort("must succeed") }
  assert_eq(q.laser_cents, 0L)
  assert_eq(q.brake_cents, 0L)
  assert_eq(q.subtotal_cents, 10500L)
}

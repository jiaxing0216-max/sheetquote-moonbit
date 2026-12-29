///|
pub(all) struct Job {
  id : String
  area_mm2 : Double
  thickness_mm : Double
  density_kg_m3 : Double
  quantity : Int
  utilization_pct : Double
  material_yuan_per_kg : Double
  cut_length_mm : Double
  cut_speed_mm_min : Double
  pierce_count : Int
  pierce_seconds : Double
  laser_yuan_per_hour : Double
  bends : Int
  bend_seconds : Double
  brake_yuan_per_hour : Double
  consumables_yuan_per_piece : Double
} derive(FromJson, ToJson)

///|
pub(all) struct Quote {
  id : String
  quantity : Int
  net_kg : Double
  purchased_kg : Double
  laser_minutes : Double
  brake_minutes : Double
  material_cents : Int64
  laser_cents : Int64
  brake_cents : Int64
  consumables_cents : Int64
  subtotal_cents : Int64
} derive(ToJson)

///|
pub(all) struct Order {
  jobs : Array[Job]
  setup_yuan : Double
  overhead_pct : Double
  margin_pct : Double
} derive(FromJson, ToJson)

///|
pub(all) struct OrderQuote {
  lines : Array[Quote]
  material_cents : Int64
  laser_cents : Int64
  brake_cents : Int64
  consumables_cents : Int64
  setup_cents : Int64
  overhead_cents : Int64
  total_cost_cents : Int64
  sale_price_cents : Int64
} derive(ToJson)

///|
fn in_range(x : Double, low : Double, high : Double) -> Bool {
  x >= low && x <= high
}

///|
// Costs are rounded once per category and line, to a whole fen.
// The positive price ceiling and input bounds keep conversion and sums safe.
fn cents(x : Double) -> Int64 {
  (x * 100.0 + 0.000000001).round().to_int64()
}

///|
pub fn validate(j : Job) -> String? {
  if j.id.length() == 0 || j.id.length() > 128 {
    return Some("id must be 1..128 characters")
  }
  if !in_range(j.area_mm2, 0.01, 100000000.0) {
    return Some("area_mm2 must be 0.01..100000000")
  }
  if !in_range(j.thickness_mm, 0.01, 100.0) {
    return Some("thickness_mm must be 0.01..100")
  }
  if !in_range(j.density_kg_m3, 1.0, 30000.0) {
    return Some("density_kg_m3 must be 1..30000")
  }
  if j.quantity < 1 || j.quantity > 100000 {
    return Some("quantity must be 1..100000")
  }
  if !in_range(j.utilization_pct, 1.0, 100.0) {
    return Some("utilization_pct must be 1..100")
  }
  if !in_range(j.material_yuan_per_kg, 0.0, 10000.0) {
    return Some("material_yuan_per_kg must be 0..10000")
  }
  if !in_range(j.cut_length_mm, 0.0, 10000000.0) {
    return Some("cut_length_mm must be 0..10000000")
  }
  if !in_range(j.cut_speed_mm_min, 0.1, 1000000.0) {
    return Some("cut_speed_mm_min must be 0.1..1000000")
  }
  if j.pierce_count < 0 || j.pierce_count > 100000 {
    return Some("pierce_count must be 0..100000")
  }
  if !in_range(j.pierce_seconds, 0.0, 600.0) ||
    !in_range(j.laser_yuan_per_hour, 0.0, 100000.0) {
    return Some("invalid laser rate or pierce duration")
  }
  if j.bends < 0 || j.bends > 10000 ||
    !in_range(j.bend_seconds, 0.0, 3600.0) ||
    !in_range(j.brake_yuan_per_hour, 0.0, 100000.0) {
    return Some("invalid brake time, bend count or rate")
  }
  if !in_range(j.consumables_yuan_per_piece, 0.0, 100000.0) {
    return Some("consumables_yuan_per_piece must be 0..100000")
  }
  None
}

///|
pub fn quote(j : Job) -> Result[Quote, String] {
  if validate(j) is Some(msg) {
    return Err(msg)
  }
  let qty = j.quantity.to_double()
  let net_kg = j.area_mm2 * j.thickness_mm * j.density_kg_m3 / 1000000000.0 * qty
  let purchased_kg = net_kg * 100.0 / j.utilization_pct
  let laser_minutes = (j.cut_length_mm / j.cut_speed_mm_min +
    j.pierce_count.to_double() * j.pierce_seconds / 60.0) * qty
  let brake_minutes = j.bends.to_double() * j.bend_seconds / 60.0 * qty
  let material = purchased_kg * j.material_yuan_per_kg
  let laser = laser_minutes / 60.0 * j.laser_yuan_per_hour
  let brake = brake_minutes / 60.0 * j.brake_yuan_per_hour
  let supplies = j.consumables_yuan_per_piece * qty
  // Cap each line to protect JS-safe integer cents and batch aggregation.
  if !in_range(material + laser + brake + supplies, 0.0, 1000000000.0) {
    return Err("line cost exceeds 1 billion yuan limit")
  }
  let material_cents = cents(material)
  let laser_cents = cents(laser)
  let brake_cents = cents(brake)
  let consumables_cents = cents(supplies)
  Ok({
    id: j.id, quantity: j.quantity, net_kg, purchased_kg, laser_minutes, brake_minutes,
    material_cents, laser_cents, brake_cents, consumables_cents,
    subtotal_cents: material_cents + laser_cents + brake_cents + consumables_cents,
  })
}

///|
pub fn quote_order(order : Order) -> Result[OrderQuote, String] {
  if order.jobs.length() < 1 || order.jobs.length() > 1000 {
    return Err("order requires 1..1000 lines")
  }
  if !in_range(order.setup_yuan, 0.0, 1000000000.0) ||
    !in_range(order.overhead_pct, 0.0, 1000.0) ||
    !in_range(order.margin_pct, 0.0, 95.0) {
    return Err("invalid batch setup, overhead or margin (margin max 95%)")
  }
  let lines : Array[Quote] = []
  let seen : Map[String, Bool] = Map([])
  let mut material_cents = 0L
  let mut laser_cents = 0L
  let mut brake_cents = 0L
  let mut consumables_cents = 0L
  for j in order.jobs {
    if seen.contains(j.id) {
      return Err("duplicate job id: " + j.id)
    }
    seen[j.id] = true
    match quote(j) {
      Err(e) => return Err(j.id + ": " + e)
      Ok(line) => {
        lines.push(line)
        material_cents += line.material_cents
        laser_cents += line.laser_cents
        brake_cents += line.brake_cents
        consumables_cents += line.consumables_cents
      }
    }
  }
  let setup_cents = cents(order.setup_yuan)
  let direct = material_cents + laser_cents + brake_cents + consumables_cents + setup_cents
  if direct > 100000000000L {
    return Err("order direct cost exceeds 1 billion yuan limit")
  }
  let overhead_cents = (direct.to_double() * order.overhead_pct / 100.0).round().to_int64()
  let total_cost_cents = direct + overhead_cents
  // Margin is a percentage of sales, not markup on cost. Round up to preserve target.
  let sale_price_cents = (total_cost_cents.to_double() / (1.0 - order.margin_pct / 100.0)).ceil().to_int64()
  Ok({
    lines, material_cents, laser_cents, brake_cents, consumables_cents, setup_cents,
    overhead_cents, total_cost_cents, sale_price_cents,
  })
}

///|
pub fn quote_one_json(input : String) -> String {
  let job : Job = @json.from_json(@json.parse(input)) catch {
    _ => return "{\"error\":\"invalid job JSON\"}"
  }
  match quote(job) {
    Ok(q) => q.to_json().stringify()
    Err(e) => ({ "error": e.to_json() } : Json).stringify()
  }
}

///|
pub fn quote_batch_json(input : String) -> String {
  let order : Order = @json.from_json(@json.parse(input)) catch {
    _ => return "{\"error\":\"invalid order JSON\"}"
  }
  match quote_order(order) {
    Ok(q) => q.to_json().stringify()
    Err(e) => ({ "error": e.to_json() } : Json).stringify()
  }
}

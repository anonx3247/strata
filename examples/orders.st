type ShipError =
  | NotFound
  | NotPending

/// Persistent storage for orders: what any store means is its model, the
/// orders it holds by id, and each method says what it does to them.
trait Db {
  /// Every order, by id.
  model orders: Dict[OrderId, Order]

  fn load(self, id: OrderId) -> Option[Order]
    ensures it == self.orders.get(id)
  fn save(mut self, id: OrderId, o: Order)
    ensures self.orders == (old self.orders).with(id, o)
}

/// Order identifiers: `ord_` followed by 6 lowercase letters or digits.
type OrderId = String
  where matches(it, "ord_[a-z0-9]{6}")

/// An order's life: placed, then shipped or cancelled, never both.
type Order =
  | Pending { id: OrderId, lines: NonEmpty[Line] }
  | Shipped { id: OrderId, lines: NonEmpty[Line], tracking: NonEmptyString }
  | Cancelled { id: OrderId, reason: NonEmptyString }

type Line = { sku: NonEmptyString, qty: Quantity, unit_price: Cents }

/// How many units of an item can be on a single line.
type Quantity = Int
  where 1 <= it && it <= 99

/// Prices are in cents and never negative.
type Cents = Int
  where it >= 0

/// Orders in memory: a faithful `Db` (`verify` proves both methods against
/// the model), for tests and for code that runs without a database. A store
/// that keeps only the last order saved would be refuted by the same proof.
type MemDb = { all: Dict[OrderId, Order] }

/// A bill for an order, sent once it ships.
type Invoice = { id: OrderId, total: Cents, paid: Bool }

/// A price offered before an order is placed, good for some days.
type Quote = { id: OrderId, total: Cents, days: Quantity }

impl Db for MemDb {
  model orders = self.all

  fn load(self, id: OrderId) -> Option[Order] {
    self.all.get(id)
  }

  fn save(mut self, id: OrderId, o: Order) {
    mut self.all.insert(id, o)
  }
}

fn total(lines: NonEmpty[Line]) -> Cents {
  sum(lines.map(line_total))
}

fn line_total(l: Line) -> Cents
  ensures it == l.qty * l.unit_price {
  l.qty * l.unit_price
}

/// Ships a pending order, for any `Db`. Proven through the model: on
/// success the order is now shipped with its lines and that tracking
/// number, and no other order changed; on failure nothing changed.
fn ship(
  mut db: Db,
  id: OrderId,
  tracking: NonEmptyString,
) -> Result[Order, ShipError]
  ensures match old db.orders.get(id) {
    Some(Pending { lines, .. }) => it == Ok(Shipped { id, lines, tracking })
      && db.orders == (old db.orders).with(id, Shipped { id, lines, tracking }),
    Some(_) => it == Err(NotPending) && db.orders == old db.orders,
    None => it == Err(NotFound) && db.orders == old db.orders,
  } {
  order := db.load(id) or { return Err(NotFound) }
  match order {
    Pending { lines, .. } => {
      o := Shipped { id, lines, tracking }
      mut db.save(id, o)
      Ok(o)
    },
    _ => Err(NotPending),
  }
}

/// Cancels a pending order, for any `Db`: a shipped one can't be.
fn cancel(
  mut db: Db,
  id: OrderId,
  reason: NonEmptyString,
) -> Result[Order, ShipError]
  ensures match old db.orders.get(id) {
    Some(Pending { .. }) => it == Ok(Cancelled { id, reason })
      && db.orders == (old db.orders).with(id, Cancelled { id, reason }),
    Some(_) => it == Err(NotPending) && db.orders == old db.orders,
    None => it == Err(NotFound) && db.orders == old db.orders,
  } {
  order := db.load(id) or { return Err(NotFound) }
  match order {
    Pending { .. } => {
      o := Cancelled { id, reason }
      mut db.save(id, o)
      Ok(o)
    },
    _ => Err(NotPending),
  }
}

/// Refunds are not designed yet: the hole has a type (`Cents`, never
/// negative), so callers can already be checked against it.
fn refund(o: Order) -> Cents
  = ?refund_policy

/// A statement's line for anything with an id and a total.
fn statement_line(x: { id: OrderId, total: Cents, .. }) -> String {
  f"{x.id}: {due(x)}"
}

/// What is owed on anything with an order's id and a total (an `Invoice`, a
/// `Quote`): its total, discounted. A structural type: any record with at
/// least these fields fits, and one copy is compiled per record type.
fn due(x: { id: OrderId, total: Cents, .. }) -> Cents
  ensures it <= x.total {
  discount(x.total)
}

/// 10% off orders of 100.00 or more.
fn discount(amount: Cents) -> Cents
  ensures it <= amount {
  if amount >= 10000 {
    amount - amount / 10
  } else {
    amount
  }
}

/// The larger of two bills of the same type, returned as that type.
fn larger[T: { total: Cents, .. }](a: T, b: T) -> T
  ensures it.total >= a.total && it.total >= b.total {
  if a.total >= b.total {
    a
  } else {
    b
  }
}

test "totals" {
  lines := [
    Line { sku: "a", qty: 3, unit_price: 100 },
    Line { sku: "b", qty: 1, unit_price: 50 },
  ]
  assert total(lines) == 350
  assert discount(20000) == 18000
}

test "dues" {
  i := Invoice { id: "ord_ab12cd", total: 20000, paid: false }
  q := Quote { id: "ord_ab12ce", total: 500, days: 30 }
  assert statement_line(i) == "ord_ab12cd: 18000"
  assert statement_line(q) == "ord_ab12ce: 500"
  assert larger(i, Invoice { ..i, total: 1 }).total == 20000
}

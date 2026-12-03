/// Accounts holding money. Every change keeps the accounts open (the
/// trait's `ensures`: there are never fewer).
trait Ledger {
  /// Every account's balance, by owner. Its type is the ledger's safety
  /// property: every operation is proven to keep each balance `Cents`,
  /// never negative.
  model balances: Dict[NonEmptyString, Cents]
  ensures len(self.balances) >= old len(self.balances)

  /// What an account holds.
  fn balance(self, id: NonEmptyString) -> Option[Cents]
    ensures it == self.balances.get(id)
  /// Opens an account with nothing in it; one already open is kept as it is.
  fn open(mut self, id: NonEmptyString)
    ensures self.balances == if old self.balances.contains(id) {
      old self.balances
    } else {
      old self.balances.with(id, 0)
    }
  /// Puts money in from outside.
  fn deposit(
    mut self,
    id: NonEmptyString,
    amount: Cents,
  ) -> Result[(), LedgerError]
    ensures match old self.balances.get(id) {
      Some(b) => it is Ok
        && self.balances == (old self.balances).with(id, b + amount),
      None => it is Err && self.balances == old self.balances,
    }
  /// Takes money out, if there is enough.
  fn withdraw(
    mut self,
    id: NonEmptyString,
    amount: Cents,
  ) -> Result[(), LedgerError]
    ensures match old self.balances.get(id) {
      Some(b) => if amount <= b {
        it is Ok
          && self.balances == (old self.balances).with(id, b - amount)
      } else {
        it is Err && self.balances == old self.balances
      },
      None => it is Err && self.balances == old self.balances,
    }
  /// Moves money between two open accounts: what leaves one arrives in the
  /// other, and no other account changes. A failed transfer changes nothing.
  fn transfer(
    mut self,
    from: NonEmptyString,
    to: NonEmptyString,
    amount: Cents,
  ) -> Result[(), LedgerError]
    ensures it is Ok == (old self.balances.contains(from)
      && old self.balances.contains(to)
      && amount <= old balance_in(self.balances, from))
    ensures it is Ok && from != to ==> self.balances == (old self.balances)
      .with(from, old balance_in(self.balances, from) - amount)
      .with(to, old balance_in(self.balances, to) + amount)
    ensures !(it is Ok && from != to) ==> self.balances == old self.balances
  /// Transfers move money without making or losing any.
  law transfer_keeps_the_total(l: Self, from: NonEmptyString, to: NonEmptyString, amount: Cents) {
    mut r := l
    before := (r.balance(from) ?? 0) + (r.balance(to) ?? 0)
    _ := mut r.transfer(from, to, amount)
    (r.balance(from) ?? 0) + (r.balance(to) ?? 0) == before
  }
  /// A transfer that fails can be retried after it: nothing was half done.
  law failed_transfer_changes_nothing(l: Self, from: NonEmptyString, to: NonEmptyString, amount: Cents) {
    mut r := l
    ok := mut r.transfer(from, to, amount)
    ok is Ok
      || r.balance(from) == l.balance(from)
        && r.balance(to) == l.balance(to)
  }
}

// A ledger: accounts holding money, wherever they are kept. The `Ledger`
// trait's model is each account's balance, and its contracts say what each
// operation does to it. `strata verify` proves the in-memory backend against
// the trait, and proves the code written over the trait through the model
// alone.

/// Money in cents: never negative, so no balance can go below zero.
type Cents = Int
  where it >= 0

type LedgerError =
  | NoAccount { id: NonEmptyString }
  | Insufficient { short_by: Cents }

/// Accounts in memory.
type MemLedger = { accounts: Dict[NonEmptyString, Cents] }

impl Ledger for MemLedger {
  model balances = self.accounts

  fn balance(self, id: NonEmptyString) -> Option[Cents] {
    self.accounts.get(id)
  }

  fn open(mut self, id: NonEmptyString) {
    if !self.accounts.contains(id) {
      mut self.accounts.insert(id, 0)
    }
  }

  fn deposit(
    mut self,
    id: NonEmptyString,
    amount: Cents,
  ) -> Result[(), LedgerError] {
    b := self.accounts.get(id) or { return Err(NoAccount { id }) }
    mut self.accounts.insert(id, b + amount)
    Ok(())
  }

  fn withdraw(
    mut self,
    id: NonEmptyString,
    amount: Cents,
  ) -> Result[(), LedgerError] {
    b := self.accounts.get(id) or { return Err(NoAccount { id }) }
    if amount > b {
      return Err(Insufficient { short_by: amount - b })
    }
    mut self.accounts.insert(id, b - amount)
    Ok(())
  }

  /// Checks the destination first, so a withdrawal is never left without
  /// its deposit.
  fn transfer(
    mut self,
    from: NonEmptyString,
    to: NonEmptyString,
    amount: Cents,
  ) -> Result[(), LedgerError] {
    if !self.accounts.contains(to) {
      return Err(NoAccount { id: to })
    }
    (mut self.withdraw(from, amount))!
    mut self.deposit(to, amount)
  }
}

/// Moves everything `from` holds into `to`, for any ledger: afterwards
/// `from` is empty and `to` holds both balances.
fn sweep(
  mut l: Ledger,
  from: NonEmptyString,
  to: NonEmptyString,
) -> Result[Cents, LedgerError]
  ensures match it {
    Ok(moved) => from == to
      || balance_in(l.balances, from) == 0
        && balance_in(l.balances, to) == moved + old balance_in(l.balances, to)
        && moved == old balance_in(l.balances, from),
    Err(_) => l.balances == old l.balances,
  } {
  all := l.balance(from) or { return Err(NoAccount { id: from }) }
  (mut l.transfer(from, to, all))!
  Ok(all)
}

/// What an account holds: `0` for one that doesn't exist.
fn balance_in(
  balances: Dict[NonEmptyString, Cents],
  id: NonEmptyString,
) -> Cents {
  balances.get(id) ?? 0
}

test "a transfer moves money and keeps the total" {
  mut l := MemLedger {
    accounts: Dict[NonEmptyString, Cents] { "ana": 500, "bo": 0 },
  }
  assert mut l.transfer("ana", "bo", 200) == Ok(())
  assert l.balance("ana") == Some(300) && l.balance("bo") == Some(200)
  assert mut l.transfer("ana", "bo", 900) == Err(Insufficient { short_by: 600 })
  assert sweep(mut l, "bo", "ana") == Ok(200)
  assert l.balance("ana") == Some(500) && l.balance("bo") == Some(0)
}

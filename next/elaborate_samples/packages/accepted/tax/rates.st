//! Taxes on amounts.

use money.amounts.{Amount, amount}

/// A fifth of an amount.
pub fn tax_on(_given: Amount) -> Amount {
  amount(_given.cents / 5)
}

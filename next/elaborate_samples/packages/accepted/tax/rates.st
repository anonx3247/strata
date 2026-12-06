//! Taxes on amounts.

use money.amounts.{Amount}

/// A fifth of an amount.
pub fn tax_on(_given: Amount) -> Amount {
  Amount { cents: _given.cents / 5 }
}

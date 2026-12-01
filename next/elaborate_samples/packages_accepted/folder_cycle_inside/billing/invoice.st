//! Invoices: one folder's modules may import each other.

use billing.tax

pub type Invoice = { pub cents: s64 }

pub fn total(_invoice: Invoice) -> s64 {
  _invoice.cents + tax.on(_invoice)
}

pub fn small() -> Invoice {
  Invoice { cents: 10 }
}

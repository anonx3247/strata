//! Taxes on invoices.

use billing.invoice.{Invoice, small}

pub fn on(_invoice: Invoice) -> s64 {
  if _invoice.cents > 100 {
    _invoice.cents / 5
  } else {
    small().cents
  }
}

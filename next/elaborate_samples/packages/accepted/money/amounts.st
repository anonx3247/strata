//! Amounts of money, in cents.

pub type Amount = { pub cents: Int }

pub fn amount(_cents: Int) -> Amount {
  Amount { cents: _cents }
}

pub fn added(_left: Amount, _right: Amount) -> Amount {
  Amount { cents: _left.cents + _right.cents }
}

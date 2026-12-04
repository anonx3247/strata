//! A program of three packages: `shop` uses `money` and `tax`, and `tax` uses `money` too, which is loaded once.

use std.io.Console


use money.amounts.{Amount, added}

use tax.rates

fn main(cap console: Console) {
  price := Amount { cents: 1000 }
  total := added(price, rates.tax_on(price))
  console.print(f"{total.cents}")
}

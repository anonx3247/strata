//! A program of three packages: `shop` uses `money` and `tax`, and `tax` uses `money` too, which is loaded once.

use core.interim.{print_line}

use money.amounts.{amount, added}

use tax.rates

fn main() {
  price := amount(1000)
  total := added(price, rates.tax_on(price))
  print_line(f"{total.cents}")
}

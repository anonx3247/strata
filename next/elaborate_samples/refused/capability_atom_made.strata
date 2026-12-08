// expect: `SystemLedger` is a capability, and a program makes none
contract Ledger: Capability {
  fn note(self, _line: String)
}

type SystemLedger =
  | TheSystemLedger

impl Ledger for SystemLedger {
  fn note(self, _line: String) {}
}

fn noted() {
  ledger := TheSystemLedger
  ledger.note("made")
}

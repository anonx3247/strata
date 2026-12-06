// expect: `Gauge` is a capability, and a program makes none
type Gauge = { level: s64 }

impl Capability for Gauge {}

fn made() -> s64 {
  gauge := Gauge { level: 1 }
  gauge.level
}

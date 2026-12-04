// expect: `bvdp` and `vls` get the same structural id: rename one
fn first() -> { vls: s64 } {
  { vls: 1 }
}
fn second() -> { bvdp: s64 } {
  { bvdp: 2 }
}

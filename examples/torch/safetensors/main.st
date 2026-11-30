use safetensors

from std.process use Process

/// The first three elements, shown.
fn first(e: safetensors.Elements) -> String {
  match e {
    safetensors.Float64s(p) => to_string(take(to_list(p), 3)),
    safetensors.Float32s(p) => to_string(take(to_list(p), 3).map(b -> safetensors.float32_value(b) ?? 0.0)),
    safetensors.Float16s(p) => "bits " + to_string(take(to_list(p), 3)),
    safetensors.BFloat16s(p) => "bits " + to_string(take(to_list(p), 3)),
    safetensors.Int64s(p) => to_string(take(to_list(p), 3)),
    safetensors.Int32s(p) => to_string(take(to_list(p), 3)),
    safetensors.UInt8s(p) => to_string(take(to_list(p), 3)),
  }
}

fn dtype(e: safetensors.Elements) -> String {
  match e {
    safetensors.Float64s(_) => "F64",
    safetensors.Float32s(_) => "F32",
    safetensors.Float16s(_) => "F16",
    safetensors.BFloat16s(_) => "BF16",
    safetensors.Int64s(_) => "I64",
    safetensors.Int32s(_) => "I32",
    safetensors.UInt8s(_) => "U8",
  }
}

/// Every 1024th byte of each 32-bit tensor read, as Python's measurement
/// touches each page: the count of those words that are odd.
fn touched(ts: List[safetensors.Tensor]) -> Int {
  mut odd := 0
  for t in ts {
    match t.elements {
      safetensors.Float32s(p) => {
        mut i := 0
        while i < len(p) {
          odd += p[i].to_int() % 2
          i += 256
        }
      },
      _ => (),
    }
  }
  odd
}

fn summary(ts: List[safetensors.Tensor]) {
  for t in ts {
    print(f"{t.name} {dtype(t.elements)} {t.shape} {first(t.elements)}")
  }
}

/// Tensors made in Strata: a float32 ramp, float64 squares, int64 and u8 counts.
fn made() -> List[safetensors.Tensor] {
  mut ramp := []
  mut i := 0
  while i < 12 {
    mut ramp.push(safetensors.float32_bits(float(i) * 0.25 - 1.0) ?? 0)
    i += 1
  }
  let zero: Float = 0.0
  mut squares := packed(6, zero)
  mut j := 0
  while j < len(squares) {
    squares[j] = float(j * j) + 0.5
    j += 1
  }
  [
    safetensors.Tensor { name: "ramp", shape: [3, 4], elements: safetensors.Float32s(to_packed(ramp)) },
    safetensors.Tensor { name: "squares", shape: [2, 3], elements: safetensors.Float64s(squares) },
    safetensors.Tensor { name: "counts", shape: [5], elements: safetensors.Int64s(to_packed([-2, -1, 0, 1, 9000000000].map(n -> n.to_i64()))) },
    safetensors.Tensor { name: "bytes", shape: [2, 2], elements: safetensors.UInt8s(to_packed([0, 1, 254, 255].map(n -> n.to_u8()))) },
  ]
}

fn main(process: Process) -> Int {
  match process.args() {
    ["roundtrip", input, output] => {
      ts := safetensors.load(input) except e {
        print("error: " + e)
        return 1
      }
      summary(ts)
      match safetensors.save(output, ts) {
        Ok(_) => 0,
        Err(e) => {
          print("error: " + e)
          1
        },
      }
    },
    ["load-mapped", input] => {
      ts := safetensors.load_mapped(input) except e {
        print("error: " + e)
        return 1
      }
      print(f"{len(ts)} tensors, {touched(ts)} odd words read")
      0
    },
    ["map", input] => {
      ts := safetensors.load_mapped(input) except e {
        print("error: " + e)
        return 1
      }
      print(f"{len(ts)} tensors")
      0
    },
    ["roundtrip-mapped", input, output] => {
      ts := safetensors.load_mapped(input) except e {
        print("error: " + e)
        return 1
      }
      summary(ts)
      match safetensors.save(output, ts) {
        Ok(_) => 0,
        Err(e) => {
          print("error: " + e)
          1
        },
      }
    },
    ["load", input] => {
      ts := safetensors.load(input) except e {
        print("error: " + e)
        return 1
      }
      print(f"{len(ts)} tensors")
      0
    },
    ["make", output] => match safetensors.save(output, made()) {
      Ok(_) => {
        summary(made())
        0
      },
      Err(e) => {
        print("error: " + e)
        1
      },
    },
    _ => {
      print("roundtrip IN OUT | roundtrip-mapped IN OUT | load IN | load-mapped IN | map IN | make OUT")
      2
    },
  }
}

from std.time use SystemClock, Clock, ms

extern c fn clear_flag()

extern c fn set_flag()

/// Holds its carrier while it waits.
extern c fn wait_flag_unmarked(ms: I64) -> Bool

/// Runs on a helper thread while its task waits.
extern c fn wait_flag_marked(ms: I64) -> Bool
  blocking

extern c fn mix(a: I64, b: Float, c: I32, s: CString, u: U8) -> I64
  blocking

extern c fn half(x: Float) -> Float
  blocking

extern c fn negate(x: I32) -> I32
  blocking

extern c fn shout(s: CString) -> String
  blocking

extern c fn out_seven(mut x: I64)
  blocking

/// Whether a task on the same carrier set the flag while another waited
/// for it in C.
pub fn seen(clock: SystemClock, marked: Bool) -> Bool {
  clear_flag()
  scope {
    outer := spawn {
      scope {
        waiter := spawn(on: Here) if marked {
          wait_flag_marked(2000.to_i64())
        } else {
          wait_flag_unmarked(300.to_i64())
        }
        spawn(on: Here) {
          clock.sleep(ms(20))
          set_flag()
        }
        await waiter
      }
    }
    await outer
  }
}

/// Each kind of argument and result, through a helper thread.
pub fn calls() -> String {
  mut x := 0.to_i64()
  out_seven(mut x)
  f"{mix(1.to_i64(), 2.5, 3, "four", 200.to_u8())} {half(3.0)} {negate(5)} {shout("hello")} {x}"
}

/// A blocking call from a task.
pub fn in_a_task() -> I64 {
  scope {
    h := spawn mix(1.to_i64(), 2.5, 3, "four", 200.to_u8())
    await h
  }
}

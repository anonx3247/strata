fn main() {
  (atx, arx) := channel()
  (btx, brx) := channel()
  scope {
    spawn {
      x := brx.recv() or 0
      atx.send(x) except { () }
      atx.close()
    }
    spawn {
      y := arx.recv() or 0
      btx.send(y) except { () }
      btx.close()
    }
  }
  atx.close()
  btx.close()
}

from std.net use Net
from std.fs use Disk, Files
from std.time use SystemClock, Clock, ms
from std.http use open

fn port(clock: SystemClock, disk: Disk) -> Int {
  for _ in 0..500 {
    match disk.read("port") {
      Ok(text) => return parse_int(text) ?? 0,
      Err(_) => clock.sleep(ms(10)),
    }
  }
  0
}

fn main(clock: SystemClock, net: Net, disk: Disk) {
  p := port(clock, disk)
  match open(net, "GET", f"http://127.0.0.1:{p}/", [], "") {
    Ok(s) => {
      mut body := s.body
      mut n := 0
      mut shown: List[String] = []
      loop {
        match mut body.read_line() {
          Ok(Some(l)) => {
            n += 1
            if l != "a" {
              mut shown.push(f"line {n}: [{l}]")
            }
          },
          Ok(None) => {
            break
          },
          Err(e) => {
            print(f"error {e}")
            break
          },
        }
      }
      mut body.close()
      for l in shown {
        print(l)
      }
      print(f"{n} lines")
    },
    Err(e) => print(f"error {e}"),
  }
}

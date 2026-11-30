//! Variance: a generic type's arguments follow the positions its parameter stands in.

type Shape =
  | Circle { r: Int }
  | Empty

type Box[T] = { held: T }

type Sink[T] = { put: (T) -> () }

type Maker[T] = { make: () -> T }

fn widen(box: Box[Circle]) -> Box[Shape] {
  box
}

fn narrow(sink: Sink[Shape]) -> Sink[Circle] {
  sink
}

fn made(maker: Maker[Circle]) -> Maker[Shape] {
  maker
}

fn boxes(all: List[Box[Circle]]) -> List[Box[Shape]] {
  all
}

fn maybe(found: Option[Circle]) -> Option[Shape] {
  found
}

//! Iteration (SPEC.md 12.7): `Iterator`, `Iterable`, and the lazy adapters.

/// One value after another.
pub trait Iterator[T] {
  /// The next value, or `None` when there is none left.
  fn next(mut self) -> Option[T]
}

/// What `for` goes through.
pub trait Iterable[T] {
  /// The values, one after another.
  fn iter(self) -> Iterator[T]
}

impl[T] Iterable[T] for List[T] {
  fn iter(self) -> Iterator[T] {
    ?primitive
  }
}

impl[T] Iterable[T] for Set[T] {
  fn iter(self) -> Iterator[T] {
    ?primitive
  }
}

impl[K, V] Iterable[(K, V)] for Dict[K, V] {
  fn iter(self) -> Iterator[(K, V)] {
    ?primitive
  }
}

impl[T] Iterable[T] for Range[T] {
  fn iter(self) -> Iterator[T] {
    ?primitive
  }
}

impl[T] Iterable[T] for RangeInclusive[T] {
  fn iter(self) -> Iterator[T] {
    ?primitive
  }
}

/// An iterator's values, each changed by a function when it is asked for.
pub type Mapped[T, U] = { source: Iterator[T], change: (T) -> U }

impl[T, U] Iterator[U] for Mapped[T, U] {
  fn next(mut self) -> Option[U] {
    item := (mut self.source.next())?
    self.change(item)
  }
}

/// An iterator's values that a test keeps, each tested when it is asked for.
pub type Filtered[T] = { source: Iterator[T], keep: (T) -> Bool }

impl[T] Iterator[T] for Filtered[T] {
  fn next(mut self) -> Option[T] {
    loop {
      item := (mut self.source.next())?
      if self.keep(item) {
        return item
      }
    }
    None
  }
}

/// The first values of an iterator.
pub type Taken[T] = { source: Iterator[T], left: Int }

impl[T] Iterator[T] for Taken[T] {
  fn next(mut self) -> Option[T] {
    if self.left <= 0 {
      return None
    }
    mut self.left = self.left - 1
    mut self.source.next()
  }
}

/// Each value of an iterator changed by a function: nothing runs until a value is asked for.
pub fn mapped[T, U](_source: Iterator[T], _change: (T) -> U) -> Iterator[U] {
  Mapped { source: _source, change: _change }
}

/// The values of an iterator that a test keeps.
pub fn filtered[T](_source: Iterator[T], _keep: (T) -> Bool) -> Iterator[T] {
  Filtered { source: _source, keep: _keep }
}

/// The first `_count` values of an iterator.
pub fn taken[T](_source: Iterator[T], _count: Int) -> Iterator[T] {
  Taken { source: _source, left: _count }
}

/// The values an iterator has left, as a list.
pub fn collected[T](mut _source: Iterator[T]) -> List[T] {
  mut items: List[T] = []
  loop {
    item := (mut _source.next()) or break
    mut items.push(item)
  }
  items
}

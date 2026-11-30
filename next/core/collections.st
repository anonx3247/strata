//! `List`, `Dict`, `Set`, the ranges, `dict` and `set` (SPEC.md 12.6).
//! Interim: each built-in operation is a `?primitive`, which the backend gives.

/// A list of values of one type.
pub type List[T] = ?primitive

/// Values by key.
pub type Dict[K, V] = ?primitive

/// Distinct values.
pub type Set[T] = ?primitive

/// A list with at least one element.
pub type NonEmpty[T] = List[T] where len(it) > 0

/// `start..end`: from `start` up to `end`, which is left out.
pub type Range[T] = { pub start: T, pub end: T }

/// `start..=last`: from `start` up to `last`, which is included.
pub type RangeInclusive[T] = { pub start: T, pub last: T }

/// `..end`: everything before `end`.
pub type RangeTo[T] = { pub end: T }

/// `start..`: everything from `start` on.
pub type RangeFrom[T] = { pub start: T }

/// `a..b`.
pub fn range[T](_start: T, _end: T) -> Range[T] {
  Range { start: _start, end: _end }
}

/// `a..=b`.
pub fn range_inclusive[T](_start: T, _last: T) -> RangeInclusive[T] {
  RangeInclusive { start: _start, last: _last }
}

/// `..b`.
pub fn range_to[T](_end: T) -> RangeTo[T] {
  RangeTo { end: _end }
}

/// `a..`.
pub fn range_from[T](_start: T) -> RangeFrom[T] {
  RangeFrom { start: _start }
}

/// `Dict { k: v }`: the dict of these pairs; a later pair replaces an earlier one of its key.
pub fn dict[K, V](_pairs: List[(K, V)]) -> Dict[K, V] {
  ?primitive
}

/// `Set { a, b }`: the set of these values.
pub fn set[T](_items: List[T]) -> Set[T] {
  ?primitive
}

impl[T] List[T] {
  /// The number of elements.
  pub fn len(self) -> Natural {
    ?primitive
  }
  /// Adds an element at the end.
  pub fn push(mut self, _item: T) {
    ?primitive
  }
  /// Takes the last element off, when there is one.
  pub fn pop(mut self) -> Option[T] {
    ?primitive
  }
  /// Puts an element before the one at an index.
  pub fn insert(mut self, _index: Int, _item: T) {
    ?primitive
  }
  /// Takes the element at an index out.
  pub fn remove(mut self, _index: Int) {
    ?primitive
  }
  /// The element at an index, when the list is that long.
  pub fn get(self, _index: Int) -> Option[T] {
    ?primitive
  }
  /// Each element changed by a function.
  pub fn map[U](self, _change: (T) -> U) -> List[U] {
    ?primitive
  }
  /// The elements a test keeps.
  pub fn filter(self, _keep: (T) -> Bool) -> List[T] {
    ?primitive
  }
  /// The lists a function gives for each element, one after the other.
  pub fn flat_map[U](self, _change: (T) -> List[U]) -> List[U] {
    ?primitive
  }
  /// One value built from the elements in order, starting from `_start`.
  pub fn fold[A](self, _start: A, _combine: (A, T) -> A) -> A {
    ?primitive
  }
  /// Whether a test holds of every element.
  pub fn all(self, _test: (T) -> Bool) -> Bool {
    ?primitive
  }
  /// Whether a test holds of some element.
  pub fn any(self, _test: (T) -> Bool) -> Bool {
    ?primitive
  }
  /// The first element a test holds of.
  pub fn find(self, _test: (T) -> Bool) -> Option[T] {
    ?primitive
  }
  /// The elements in order, the smallest first. The element type needs an `Ord` (bounds are not built: the backend refuses one without).
  pub fn sorted(self) -> List[T] {
    ?primitive
  }
  /// The first element, when there is one.
  pub fn first(self) -> Option[T] {
    ?primitive
  }
  /// The last element, when there is one.
  pub fn last(self) -> Option[T] {
    ?primitive
  }
  /// The elements in the opposite order.
  pub fn reversed(self) -> List[T] {
    ?primitive
  }
  /// The first `_count` elements, or all when there are fewer.
  pub fn take(self, _count: Int) -> List[T] {
    ?primitive
  }
  /// The elements after the first `_count`.
  pub fn drop(self, _count: Int) -> List[T] {
    ?primitive
  }
  /// The elements from index `_from` up to `_to`, which is left out.
  pub fn slice(self, _from: Int, _to: Int) -> List[T] {
    ?primitive
  }
  /// Whether an element equals `_item`.
  pub fn contains(self, _item: T) -> Bool {
    ?primitive
  }
  /// Each element with its index.
  pub fn enumerate(self) -> List[(Int, T)] {
    ?primitive
  }
  /// The pairs of the elements of two lists at the same index.
  pub fn zip[U](self, _other: List[U]) -> List[(T, U)] {
    ?primitive
  }
}

impl Range[Int] {
  /// The number of integers in the range.
  pub fn len(self) -> Natural {
    ?primitive
  }
  /// Whether the range holds a number.
  pub fn contains(self, _number: Int) -> Bool {
    ?primitive
  }
  /// Whether a test holds of every number of the range.
  pub fn all(self, _test: (Int) -> Bool) -> Bool {
    ?primitive
  }
  /// Whether a test holds of some number of the range.
  pub fn any(self, _test: (Int) -> Bool) -> Bool {
    ?primitive
  }
}

impl[T] Index[Int, T] for List[T] {
  fn at(self, key: Int) -> T {
    ?primitive
  }
  fn set(mut self, key: Int, value: T) {
    ?primitive
  }
}

impl[T] Index[s8, T] for List[T] {
  fn at(self, key: s8) -> T {
    ?primitive
  }
  fn set(mut self, key: s8, value: T) {
    ?primitive
  }
}

impl[T] Index[u8, T] for List[T] {
  fn at(self, key: u8) -> T {
    ?primitive
  }
  fn set(mut self, key: u8, value: T) {
    ?primitive
  }
}

impl[T] Index[s16, T] for List[T] {
  fn at(self, key: s16) -> T {
    ?primitive
  }
  fn set(mut self, key: s16, value: T) {
    ?primitive
  }
}

impl[T] Index[u16, T] for List[T] {
  fn at(self, key: u16) -> T {
    ?primitive
  }
  fn set(mut self, key: u16, value: T) {
    ?primitive
  }
}

impl[T] Index[s32, T] for List[T] {
  fn at(self, key: s32) -> T {
    ?primitive
  }
  fn set(mut self, key: s32, value: T) {
    ?primitive
  }
}

impl[T] Index[u32, T] for List[T] {
  fn at(self, key: u32) -> T {
    ?primitive
  }
  fn set(mut self, key: u32, value: T) {
    ?primitive
  }
}

impl[T] Index[s64, T] for List[T] {
  fn at(self, key: s64) -> T {
    ?primitive
  }
  fn set(mut self, key: s64, value: T) {
    ?primitive
  }
}

impl[T] Index[u64, T] for List[T] {
  fn at(self, key: u64) -> T {
    ?primitive
  }
  fn set(mut self, key: u64, value: T) {
    ?primitive
  }
}

impl[T] Index[Range[Int], List[T]] for List[T] {
  fn at(self, key: Range[Int]) -> List[T] {
    ?primitive
  }
  fn set(mut self, key: Range[Int], value: List[T]) {
    ?primitive
  }
}

impl[T] Add for List[T] {
  fn add(self, other: List[T]) -> List[T] {
    ?primitive
  }
}

impl[K, V] Dict[K, V] {
  /// The number of entries.
  pub fn len(self) -> Natural {
    ?primitive
  }
  /// The value of a key, when the dict has it.
  pub fn get(self, _key: K) -> Option[V] {
    ?primitive
  }
  /// Whether the dict has a key.
  pub fn contains(self, _key: K) -> Bool {
    ?primitive
  }
  /// Sets a key's value.
  pub fn insert(mut self, _key: K, _value: V) {
    ?primitive
  }
  /// The dict with one key's value set.
  pub fn inserted(self, _key: K, _value: V) -> Dict[K, V] {
    ?primitive
  }
  /// Takes a key out.
  pub fn remove(mut self, _key: K) {
    ?primitive
  }
  /// The keys.
  pub fn keys(self) -> List[K] {
    ?primitive
  }
  /// The values.
  pub fn values(self) -> List[V] {
    ?primitive
  }
  /// The entries, each a key and its value.
  pub fn items(self) -> List[(K, V)] {
    ?primitive
  }
}

impl[K, V] Index[K, V] for Dict[K, V] {
  fn at(self, key: K) -> V {
    ?primitive
  }
  fn set(mut self, key: K, value: V) {
    ?primitive
  }
}

impl[T] Set[T] {
  /// The number of values.
  pub fn len(self) -> Natural {
    ?primitive
  }
  /// Whether the set has a value.
  pub fn contains(self, _item: T) -> Bool {
    ?primitive
  }
  /// Adds a value.
  pub fn insert(mut self, _item: T) {
    ?primitive
  }
  /// Takes a value out.
  pub fn remove(mut self, _item: T) {
    ?primitive
  }
  /// The values of either set.
  pub fn union(self, _other: Set[T]) -> Set[T] {
    ?primitive
  }
  /// The values of both sets.
  pub fn intersection(self, _other: Set[T]) -> Set[T] {
    ?primitive
  }
  /// The values of this set that `_other` lacks.
  pub fn difference(self, _other: Set[T]) -> Set[T] {
    ?primitive
  }
  /// The values, as a list.
  pub fn to_list(self) -> List[T] {
    ?primitive
  }
}

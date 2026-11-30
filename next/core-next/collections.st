//! `List`, `Dict`, `Set`, the ranges, `dict` and `set` (SPEC.md 12.6), written over the runtime's raw memory.
//! A list is a buffer and a length. The buffer's first word counts the items written to it and its second is its room; a push writes in place when the list ends where the buffer's items end, and copies otherwise, so a list another list was pushed from keeps its items.
//! Interim: a `Dict` and a `Set` are lists searched from the start (hashing needs trait bounds, not built yet), and setting an item copies the list (in place needs counting, at L2).

use runtime.{word_of, value_of, runtime_allocate, runtime_fail, runtime_load, runtime_store, runtime_copy_words}

/// A list of values of one type.
pub type List[T] = { buffer: s64, length: s64 }

/// A dict from keys to values: the keys and the values, each at the same place in its list.
pub type Dict[K, V] =
  | DictOf
  with { held_keys: List[K], held_values: List[V] }

/// A set of values, each once.
pub type Set[T] =
  | SetOf
  with { items: List[T] }

/// `start..end`: from `start` up to `end`, without it.
pub type Range[T] = { pub start: T, pub end: T }

/// `start..=last`: from `start` up to `last`, with it.
pub type RangeInclusive[T] = { pub start: T, pub last: T }

/// `..end`.
pub type RangeTo[T] = { pub end: T }

/// `start..`.
pub type RangeFrom[T] = { pub start: T }

pub fn range[T](_start: T, _end: T) -> Range[T] {
  Range { start: _start, end: _end }
}

pub fn range_inclusive[T](_start: T, _last: T) -> RangeInclusive[T] {
  RangeInclusive { start: _start, last: _last }
}

pub fn range_to[T](_end: T) -> RangeTo[T] {
  RangeTo { end: _end }
}

pub fn range_from[T](_start: T) -> RangeFrom[T] {
  RangeFrom { start: _start }
}

/// The list of no items.
pub fn empty_list[T]() -> List[T] {
  List { buffer: 0, length: 0 }
}

/// The dict of these pairs; a later pair of a key replaces an earlier one.
pub fn dict[K, V](_pairs: List[(K, V)]) -> Dict[K, V] {
  mut made: Dict[K, V] = DictOf { held_keys: empty_list(), held_values: empty_list() }
  for pair in _pairs {
    mut made.insert(pair.0, pair.1)
  }
  made
}

/// The set of these items.
pub fn set[T](_items: List[T]) -> Set[T] {
  mut made: Set[T] = SetOf { items: empty_list() }
  for item in _items {
    mut made.insert(item)
  }
  made
}

/// A list of the first `count` items of `list` in a buffer of its own with room for `room`.
fn copied[T](_list: List[T], _count: s64, _room: s64) -> List[T] {
  buffer := runtime_allocate(_room + 2)
  if _count > 0 {
    _ := runtime_copy_words(buffer + 16, _list.buffer + 16, _count)
  }
  _ := runtime_store(buffer, 0, _count)
  _ := runtime_store(buffer, 1, _room)
  List { buffer: buffer, length: _count }
}

impl[T] List[T] {
  /// The number of items.
  pub fn len(self) -> Natural {
    value_of(self.length)
  }
  /// The item at an index inside the list.
  pub fn item(self, _index: Int) -> T {
    index: s64 = word_of(_index)
    if index < 0 || index >= self.length {
      _ := runtime_fail(1)
    }
    value_of(runtime_load(self.buffer, index + 2))
  }
  /// Adds an item at the end.
  pub fn push(mut self, _item: T) {
    count := self.length
    if count == 0 || runtime_load(self.buffer, 0) != count || runtime_load(self.buffer, 1) == count {
      room: s64 = if count < 4 {
        8
      } else {
        count * 2
      }
      self = copied(self, count, room)
    }
    _ := runtime_store(self.buffer, count + 2, word_of(_item))
    _ := runtime_store(self.buffer, 0, count + 1)
    self = List { buffer: self.buffer, length: count + 1 }
  }
  /// Takes the last item off, if there is one.
  pub fn pop(mut self) -> Option[T] {
    if self.length == 0 {
      return None
    }
    last: T = value_of(runtime_load(self.buffer, self.length + 1))
    self = List { buffer: self.buffer, length: self.length - 1 }
    Some(last)
  }
  /// Puts an item at an index, moving the items from there on up by one.
  pub fn insert(mut self, _index: Int, _item: T) {
    index: s64 = word_of(_index)
    if index < 0 || index > self.length {
      _ := runtime_fail(1)
    }
    mut made: List[T] = empty_list()
    mut at: s64 = 0
    while at < self.length {
      if at == index {
        mut made.push(_item)
      }
      mut made.push(value_of(runtime_load(self.buffer, at + 2)))
      at += 1
    }
    if index == self.length {
      mut made.push(_item)
    }
    self = made
  }
  /// Takes the item at an index out, moving the items after it down by one.
  pub fn remove(mut self, _index: Int) {
    index: s64 = word_of(_index)
    if index < 0 || index >= self.length {
      _ := runtime_fail(1)
    }
    mut made: List[T] = empty_list()
    mut at: s64 = 0
    while at < self.length {
      if at != index {
        mut made.push(value_of(runtime_load(self.buffer, at + 2)))
      }
      at += 1
    }
    self = made
  }
  /// The item at an index, if the list has one there.
  pub fn get(self, _index: Int) -> Option[T] {
    index: s64 = word_of(_index)
    if index < 0 || index >= self.length {
      return None
    }
    Some(value_of(runtime_load(self.buffer, index + 2)))
  }
  /// The list with one item set, in a buffer of its own.
  pub fn with_item(self, _index: Int, _item: T) -> List[T] {
    index: s64 = word_of(_index)
    if index < 0 || index >= self.length {
      _ := runtime_fail(1)
    }
    made := copied(self, self.length, self.length)
    _ := runtime_store(made.buffer, index + 2, word_of(_item))
    made
  }
  /// Each item changed by a function.
  pub fn map[U](self, _change: (T) -> U) -> List[U] {
    mut made: List[U] = empty_list()
    for item in self {
      mut made.push(_change(item))
    }
    made
  }
  /// The items a test keeps.
  pub fn filter(self, _keep: (T) -> Bool) -> List[T] {
    mut made: List[T] = empty_list()
    for item in self {
      if _keep(item) {
        mut made.push(item)
      }
    }
    made
  }
  /// The lists a function gives for each item, one after the other.
  pub fn flat_map[U](self, _change: (T) -> List[U]) -> List[U] {
    mut made: List[U] = empty_list()
    for item in self {
      for inner in _change(item) {
        mut made.push(inner)
      }
    }
    made
  }
  /// The items combined one by one from a start.
  pub fn fold[A](self, _start: A, _combine: (A, T) -> A) -> A {
    mut total := _start
    for item in self {
      total = _combine(total, item)
    }
    total
  }
  pub fn all(self, _test: (T) -> Bool) -> Bool {
    for item in self {
      if !_test(item) {
        return false
      }
    }
    true
  }
  pub fn any(self, _test: (T) -> Bool) -> Bool {
    for item in self {
      if _test(item) {
        return true
      }
    }
    false
  }
  /// The first item a test takes.
  pub fn find(self, _test: (T) -> Bool) -> Option[T] {
    for item in self {
      if _test(item) {
        return Some(item)
      }
    }
    None
  }
  /// The elements in order, the smallest first. The element type needs an `Ord`: bounds are not built yet, so this has no code; `sorted_by` takes the order as a function.
  pub fn sorted(self) -> List[T] {
    ?primitive
  }
  /// The elements in the order `less` gives, the smallest first; equal ones stay in their order.
  pub fn sorted_by(self, _less: (T, T) -> Bool) -> List[T] {
    mut made: List[T] = empty_list()
    for item in self {
      mut placed: List[T] = empty_list()
      mut done := false
      for other in made {
        if !done && _less(item, other) {
          mut placed.push(item)
          done = true
        }
        mut placed.push(other)
      }
      if !done {
        mut placed.push(item)
      }
      made = placed
    }
    made
  }
  pub fn first(self) -> Option[T] {
    self.get(0)
  }
  pub fn last(self) -> Option[T] {
    if self.length == 0 {
      return None
    }
    Some(value_of(runtime_load(self.buffer, self.length + 1)))
  }
  pub fn reversed(self) -> List[T] {
    mut made: List[T] = empty_list()
    mut at := self.length
    while at > 0 {
      at -= 1
      mut made.push(value_of(runtime_load(self.buffer, at + 2)))
    }
    made
  }
  /// The first `count` items, or all of them when there are fewer.
  pub fn take(self, _count: Int) -> List[T] {
    self.slice(0, _count)
  }
  /// The items after the first `count`.
  pub fn drop(self, _count: Int) -> List[T] {
    self.slice(_count, self.len())
  }
  /// The items from `from` up to `to`, both kept inside the list.
  pub fn slice(self, _from: Int, _to: Int) -> List[T] {
    mut from: s64 = word_of(_from)
    mut to: s64 = word_of(_to)
    if from < 0 {
      from = 0
    }
    if to > self.length {
      to = self.length
    }
    mut made: List[T] = empty_list()
    while from < to {
      mut made.push(value_of(runtime_load(self.buffer, from + 2)))
      from += 1
    }
    made
  }
  pub fn contains(self, _item: T) -> Bool {
    for other in self {
      if other == _item {
        return true
      }
    }
    false
  }
  /// Each item with its index.
  pub fn enumerate(self) -> List[(Int, T)] {
    mut made: List[(Int, T)] = empty_list()
    mut at: Int = 0
    for item in self {
      mut made.push((at, item))
      at += 1
    }
    made
  }
  /// Each item with the item of `other` at its index, as far as both lists go.
  pub fn zip[U](self, _other: List[U]) -> List[(T, U)] {
    mut made: List[(T, U)] = empty_list()
    mut at: Int = 0
    for item in self {
      match _other.get(at) {
        Some(second) => {
          mut made.push((item, second))
        },
        None => {},
      }
      at += 1
    }
    made
  }
}

impl[T] Index[Int, T] for List[T] {
  fn at(self, key: Int) -> T {
    self.item(key)
  }
  fn set(mut self, key: Int, value: T) {
    self = self.with_item(key, value)
  }
}

impl[T] Index[s8, T] for List[T] {
  fn at(self, key: s8) -> T {
    self.item(value_of(word_of(key)))
  }
  fn set(mut self, key: s8, value: T) {
    self = self.with_item(value_of(word_of(key)), value)
  }
}

impl[T] Index[u8, T] for List[T] {
  fn at(self, key: u8) -> T {
    self.item(value_of(word_of(key)))
  }
  fn set(mut self, key: u8, value: T) {
    self = self.with_item(value_of(word_of(key)), value)
  }
}

impl[T] Index[s16, T] for List[T] {
  fn at(self, key: s16) -> T {
    self.item(value_of(word_of(key)))
  }
  fn set(mut self, key: s16, value: T) {
    self = self.with_item(value_of(word_of(key)), value)
  }
}

impl[T] Index[u16, T] for List[T] {
  fn at(self, key: u16) -> T {
    self.item(value_of(word_of(key)))
  }
  fn set(mut self, key: u16, value: T) {
    self = self.with_item(value_of(word_of(key)), value)
  }
}

impl[T] Index[s32, T] for List[T] {
  fn at(self, key: s32) -> T {
    self.item(value_of(word_of(key)))
  }
  fn set(mut self, key: s32, value: T) {
    self = self.with_item(value_of(word_of(key)), value)
  }
}

impl[T] Index[u32, T] for List[T] {
  fn at(self, key: u32) -> T {
    self.item(value_of(word_of(key)))
  }
  fn set(mut self, key: u32, value: T) {
    self = self.with_item(value_of(word_of(key)), value)
  }
}

impl[T] Index[s64, T] for List[T] {
  fn at(self, key: s64) -> T {
    self.item(value_of(word_of(key)))
  }
  fn set(mut self, key: s64, value: T) {
    self = self.with_item(value_of(word_of(key)), value)
  }
}

impl[T] Index[u64, T] for List[T] {
  fn at(self, key: u64) -> T {
    self.item(value_of(word_of(key)))
  }
  fn set(mut self, key: u64, value: T) {
    self = self.with_item(value_of(word_of(key)), value)
  }
}

impl[T] Index[Range[Int], List[T]] for List[T] {
  fn at(self, key: Range[Int]) -> List[T] {
    self.slice(key.start, key.end)
  }
  fn set(mut self, key: Range[Int], value: List[T]) {
    self = self.slice(0, key.start) + value + self.slice(key.end, self.len())
  }
}

impl[T] Add for List[T] {
  fn add(self, other: List[T]) -> List[T] {
    mut made := copied(self, self.length, self.length + other.length)
    for item in other {
      mut made.push(item)
    }
    made
  }
}

impl[K, V] Dict[K, V] {
  /// The number of entries.
  pub fn len(self) -> Natural {
    self.held_keys.len()
  }
  /// Where a key is among the keys, or -1.
  fn place(self, _key: K) -> Int {
    mut at: Int = 0
    for other in self.held_keys {
      if other == _key {
        return at
      }
      at += 1
    }
    -1
  }
  pub fn get(self, _key: K) -> Option[V] {
    self.held_values.get(self.place(_key))
  }
  pub fn contains(self, _key: K) -> Bool {
    self.place(_key) >= 0
  }
  /// Sets a key's value, adding the key when the dict lacks it.
  pub fn insert(mut self, _key: K, _value: V) {
    at := self.place(_key)
    if at >= 0 {
      self = DictOf { held_keys: self.held_keys, held_values: self.held_values.with_item(at, _value) }
    } else {
      mut keys := self.held_keys
      mut values := self.held_values
      mut keys.push(_key)
      mut values.push(_value)
      self = DictOf { held_keys: keys, held_values: values }
    }
  }
  /// A copy with one entry set.
  pub fn inserted(self, _key: K, _value: V) -> Dict[K, V] {
    mut made := self
    mut made.insert(_key, _value)
    made
  }
  pub fn remove(mut self, _key: K) {
    at := self.place(_key)
    if at >= 0 {
      mut keys := self.held_keys
      mut values := self.held_values
      mut keys.remove(at)
      mut values.remove(at)
      self = DictOf { held_keys: keys, held_values: values }
    }
  }
  pub fn keys(self) -> List[K] {
    self.held_keys
  }
  pub fn values(self) -> List[V] {
    self.held_values
  }
  pub fn items(self) -> List[(K, V)] {
    self.held_keys.zip(self.held_values)
  }
}

impl[K, V] Index[K, V] for Dict[K, V] {
  fn at(self, key: K) -> V {
    match self.get(key) {
      Some(found) => found,
      None => value_of(runtime_fail(4)),
    }
  }
  fn set(mut self, key: K, value: V) {
    mut self.insert(key, value)
  }
}

impl[T] Set[T] {
  /// The number of values.
  pub fn len(self) -> Natural {
    self.items.len()
  }
  pub fn contains(self, _item: T) -> Bool {
    self.items.contains(_item)
  }
  pub fn insert(mut self, _item: T) {
    if !self.items.contains(_item) {
      mut items := self.items
      mut items.push(_item)
      self = SetOf { items: items }
    }
  }
  pub fn remove(mut self, _item: T) {
    self = SetOf { items: self.items.filter(other -> !(other == _item)) }
  }
  /// The values of either set.
  pub fn union(self, _other: Set[T]) -> Set[T] {
    mut made := self
    for item in _other.items {
      mut made.insert(item)
    }
    made
  }
  /// The values of both sets.
  pub fn intersection(self, _other: Set[T]) -> Set[T] {
    SetOf { items: self.items.filter(item -> _other.contains(item)) }
  }
  /// The values of this set that `_other` lacks.
  pub fn difference(self, _other: Set[T]) -> Set[T] {
    SetOf { items: self.items.filter(item -> !_other.contains(item)) }
  }
  pub fn to_list(self) -> List[T] {
    self.items
  }
}

impl[T] Eq for List[T] {
  fn eq(self, other: List[T]) -> Bool {
    if self.length != other.length {
      return false
    }
    mut at: Int = 0
    for item in self {
      if !(item == other.item(at)) {
        return false
      }
      at += 1
    }
    true
  }
}

impl[K, V] Eq for Dict[K, V] {
  fn eq(self, other: Dict[K, V]) -> Bool {
    if self.len() != other.len() {
      return false
    }
    mut at: Int = 0
    for key in self.held_keys {
      place := other.place(key)
      if place < 0 || !(self.held_values.item(at) == other.held_values.item(place)) {
        return false
      }
      at += 1
    }
    true
  }
}

impl[T] Eq for Set[T] {
  fn eq(self, other: Set[T]) -> Bool {
    self.len() == other.len() && self.items.all(item -> other.contains(item))
  }
}

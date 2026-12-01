//! `List`, `Dict`, `Set`, the ranges, `dict` and `set` (SPEC.md 12.6), written over the runtime's raw memory.
//! A list is a buffer and a length. The buffer's first word counts the items written to it and its second is its room; a push writes in place when the list ends where the buffer's items end, and copies otherwise, so a list another list was pushed from keeps its items.
//! A dict and a set keep their keys in a list, in the order they were added, and find one through a table of the keys' places, by the key's hash. The table is shared by the copies of a dict as a list's buffer is: a slot is only ever filled, and a place past a copy's own keys, or whose key differs, is not that copy's.
//! Counts (SPEC.md 10.1) are kept by hand here and nowhere else: a buffer holds one count of each item written to it (`retain` where an item is stored, `release` where one is taken out, and the backend's release of a buffer lets go of them all); the backend counts the buffers and tables themselves, as the values of `Buffer`. An item is set, and a list's length changed, where it is when one place holds the list and one list the buffer (`held_once`); otherwise in a copy.
//! Interim: the hash is the backend's structural one (`hash_of`), until `Hash` bounds are built.

use runtime.{
  word_of,
  value_of,
  owned_of,
  retain,
  release,
  held_once,
  runtime_allocate,
  runtime_fail,
  runtime_load,
  runtime_store,
  runtime_copy_words,
  hash_of,
  int_word,
  int_of,
  same_value,
}

/// The block a list keeps its items in: the count of items written, its room, then the items. A table of a dict is one of plain words: its room, the count of slots filled, then the slots. A buffer is made and read through the runtime, never as a record; the word 0 is no buffer.
pub type Buffer[T] = { first: T }

/// A list of values of one type.
pub type List[T] = { buffer: Buffer[T], length: s64 }

/// A dict from keys to values: the keys and the values, each at the same place in its list.
pub type Dict[K, V] =
  | DictOf { held_keys: List[K], held_values: List[V], table: Buffer[s64] }

/// A set of values, each once.
pub type Set[T] =
  | SetOf { items: List[T], table: Buffer[s64] }

/// A list with at least one element.
pub type NonEmpty[T] = List[T] where it.len() > 0

/// `start..end`: from `start` up to `end`, without it.
pub type Range[T] = { pub start: T, pub end: T }

/// `start..=last`: from `start` up to `last`, with it.
pub type RangeInclusive[T] = { pub start: T, pub last: T }

/// `..end`.
pub type RangeTo[T] = { pub end: T }

/// `start..`.
pub type RangeFrom[T] = { pub start: T }

pub fn range[T](_start, _end: T) -> Range[T] {
  Range { start: _start, end: _end }
}

pub fn range_inclusive[T](_start, _last: T) -> RangeInclusive[T] {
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
  List { buffer: value_of(0), length: 0 }
}

/// The list of the `count` items a block holds after its first two words, which give how many are written and its room: what the backend builds a list literal as.
pub fn list_of_block[T](block: Buffer[T], count: s64) -> List[T] {
  List { buffer: block, length: count }
}

/// The dict of these pairs; a later pair of a key replaces an earlier one.
pub fn dict[K, V](_pairs: List[(K, V)]) -> Dict[K, V] {
  mut made: Dict[K, V] = DictOf {
    held_keys: empty_list(),
    held_values: empty_list(),
    table: value_of(0),
  }
  for pair in _pairs {
    mut made.insert(key: pair.0, value: pair.1)
  }
  made
}

/// The set of these items.
pub fn set[T](_items: List[T]) -> Set[T] {
  mut made: Set[T] = SetOf { items: empty_list(), table: value_of(0) }
  for item in _items {
    mut made.insert(item)
  }
  made
}

/// A list of the first `count` items of `list` in a buffer of its own with room for `room`.
fn copied[T](
  list: List[T],
  count: s64,
  room: s64 where it >= 0 && it <= 9223372036854775805,
) -> List[T] {
  buffer := runtime_allocate(room + 2)
  if count > 0 {
    _ := runtime_copy_words(
      to: buffer + 16,
      from: word_of(list.buffer) + 16,
      count,
    )
  }
  _ := runtime_store(address: buffer, offset: 0, value: count)
  _ := runtime_store(address: buffer, offset: 1, value: room)
  mut at: s64 = 0
  while at < count {
    item: T = value_of(runtime_load(address: buffer, offset: at + 2))
    retain(item)
    at += 1
  }
  List { buffer: owned_of(buffer), length: count }
}

/// Puts the place `index` of a key in a table of places, at the first free slot from the key's hash. The table's first word is its room, its second how many slots are filled; a slot holds 0 or a place plus 1.
fn fill_slot(slots: Buffer[s64] where word_of(it) != 0, hash, index: s64) {
  table := word_of(slots)
  room := runtime_load(address: table, offset: 0)
  mut at := hash % room
  while runtime_load(address: table, offset: at + 2) != 0 {
    at = (at + 1) % room
  }
  _ := runtime_store(address: table, offset: at + 2, value: index + 1)
  _ := runtime_store(
    address: table,
    offset: 1,
    value: runtime_load(address: table, offset: 1) + 1,
  )
}

/// A new table of `room` slots holding the place of each of `keys`.
fn table_of[T](
  keys: List[T],
  room: s64 where it >= 0 && it <= 9223372036854775805,
) -> Buffer[s64] {
  made := runtime_allocate(room + 2)
  _ := runtime_store(address: made, offset: 0, value: room)
  table: Buffer[s64] = owned_of(made)
  mut at: s64 = 0
  while at < keys.length {
    key: T = value_of(
      runtime_load(address: word_of(keys.buffer), offset: at + 2),
    )
    fill_slot(slots: table, hash: hash_of(key), index: at)
    at += 1
  }
  table
}

/// The place of `key` among `keys` through their table, or -1.
fn place_of[T](keys: List[T], slots: Buffer[s64], key: T) -> s64 {
  table := word_of(slots)
  if table == 0 {
    return -1
  }
  room := runtime_load(address: table, offset: 0)
  mut at := hash_of(key) % room
  mut held := runtime_load(address: table, offset: at + 2)
  while held != 0 {
    if held <= keys.length {
      other: T = value_of(
        runtime_load(address: word_of(keys.buffer), offset: held + 1),
      )
      if same_value(left: other, right: key) {
        return held - 1
      }
    }
    at = (at + 1) % room
    held = runtime_load(address: table, offset: at + 2)
  }
  -1
}

/// A table with a free slot for one more key than `keys`: `table` when under half of it is filled, else a new one of twice the room.
fn table_with_room[T](keys: List[T], table: Buffer[s64]) -> Buffer[s64] {
  if word_of(table) != 0
    && (runtime_load(address: word_of(table), offset: 1) + 1) * 2
      <= runtime_load(address: word_of(table), offset: 0) {
    return table
  }
  room := if keys.length < 4 {
    16
  } else {
    keys.length * 4
  }
  table_of(keys, room)
}

impl[T] List[T] {
  /// The number of items.
  pub fn len(self) -> Natural {
    int_of(self.length)
  }
  /// The item at an index inside the list.
  pub fn item(self, _index: Int) -> T {
    index_ := int_word(_index)
    if index_ < 0 || index_ >= self.length {
      _ := runtime_fail(1)
    }
    value_of(runtime_load(address: word_of(self.buffer), offset: index_ + 2))
  }
  /// Adds an item at the end.
  pub fn push(mut self, _item: T) {
    count := self.length
    if count == 0
      || runtime_load(address: word_of(self.buffer), offset: 0) != count
      || runtime_load(address: word_of(self.buffer), offset: 1) == count {
      room := if count < 4 {
        8
      } else {
        count * 2
      }
      self = copied(list: self, count, room)
    }
    retain(_item)
    _ := runtime_store(
      address: word_of(self.buffer),
      offset: count + 2,
      value: word_of(_item),
    )
    _ := runtime_store(
      address: word_of(self.buffer),
      offset: 0,
      value: count + 1,
    )
    mut self.length = count + 1
  }
  /// Takes the last item off, if there is one.
  pub fn pop(mut self) -> Option[T] {
    if self.length == 0 {
      return None
    }
    at := self.length - 1
    if held_once(self)
      && held_once(self.buffer)
      && runtime_load(address: word_of(self.buffer), offset: 0) == self.length {
      taken: T = owned_of(
        runtime_load(address: word_of(self.buffer), offset: at + 2),
      )
      _ := runtime_store(address: word_of(self.buffer), offset: 0, value: at)
      mut self.length = at
      return Some(taken)
    }
    last: T = value_of(
      runtime_load(address: word_of(self.buffer), offset: at + 2),
    )
    mut self.length = at
    Some(last)
  }
  /// Sets the item at an index inside the list: where it is when nothing else holds the list or its buffer, else in a copy.
  pub fn put(mut self, index: Int, item: T) {
    index_ := int_word(index)
    if index_ < 0 || index_ >= self.length {
      _ := runtime_fail(1)
    }
    if held_once(self) && held_once(self.buffer) {
      before: T = value_of(
        runtime_load(address: word_of(self.buffer), offset: index_ + 2),
      )
      retain(item)
      _ := runtime_store(
        address: word_of(self.buffer),
        offset: index_ + 2,
        value: word_of(item),
      )
      release(before)
    } else {
      self = self.with_item(index, item)
    }
  }
  /// Puts an item at an index, moving the items from there on up by one.
  pub fn insert(mut self, index: Int, item: T) {
    index_ := int_word(index)
    if index_ < 0 || index_ > self.length {
      _ := runtime_fail(1)
    }
    mut made: List[T] = empty_list()
    mut at: s64 = 0
    while at < self.length {
      if at == index_ {
        mut made.push(item)
      }
      mut made.push(
        value_of(runtime_load(address: word_of(self.buffer), offset: at + 2)),
      )
      at += 1
    }
    if index_ == self.length {
      mut made.push(item)
    }
    self = made
  }
  /// Takes the item at an index out, moving the items after it down by one.
  pub fn remove(mut self, _index: Int) {
    index_ := int_word(_index)
    if index_ < 0 || index_ >= self.length {
      _ := runtime_fail(1)
    }
    mut made: List[T] = empty_list()
    mut at: s64 = 0
    while at < self.length {
      if at != index_ {
        mut made.push(
          value_of(runtime_load(address: word_of(self.buffer), offset: at + 2)),
        )
      }
      at += 1
    }
    self = made
  }
  /// The item at an index, if the list has one there.
  pub fn get(self, _index: Int) -> Option[T] {
    index_ := int_word(_index)
    if index_ < 0 || index_ >= self.length {
      return None
    }
    Some(
      value_of(runtime_load(address: word_of(self.buffer), offset: index_ + 2)),
    )
  }
  /// The list with one item set, in a buffer of its own.
  pub fn with_item(self, index: Int, item: T) -> List[T] {
    index_ := int_word(index)
    if index_ < 0 || index_ >= self.length {
      _ := runtime_fail(1)
    }
    made := copied(list: self, count: self.length, room: self.length)
    before: T = value_of(
      runtime_load(address: word_of(made.buffer), offset: index_ + 2),
    )
    retain(item)
    _ := runtime_store(
      address: word_of(made.buffer),
      offset: index_ + 2,
      value: word_of(item),
    )
    release(before)
    made
  }
  /// Each item changed by a function.
  pub fn map[U](self, _change: (T) -> U) -> List[U] {
    mut made: List[U] = empty_list()
    for item_ in self {
      mut made.push(_change(item_))
    }
    made
  }
  /// The items a test keeps.
  pub fn filter(self, _keep: (T) -> Bool) -> List[T] {
    mut made: List[T] = empty_list()
    for item_ in self {
      if _keep(item_) {
        mut made.push(item_)
      }
    }
    made
  }
  /// The lists a function gives for each item, one after the other.
  pub fn flat_map[U](self, _change: (T) -> List[U]) -> List[U] {
    mut made: List[U] = empty_list()
    for item_ in self {
      for inner in _change(item_) {
        mut made.push(inner)
      }
    }
    made
  }
  /// The items combined one by one from a start.
  pub fn fold[A](self, start: A, combine: (A, T) -> A) -> A {
    mut total := start
    for item_ in self {
      total = combine(total, item_)
    }
    total
  }
  pub fn all(self, _test: (T) -> Bool) -> Bool {
    for item_ in self {
      if !_test(item_) {
        return false
      }
    }
    true
  }
  pub fn any(self, _test: (T) -> Bool) -> Bool {
    for item_ in self {
      if _test(item_) {
        return true
      }
    }
    false
  }
  /// The first item a test takes.
  pub fn find(self, _test: (T) -> Bool) -> Option[T] {
    for item_ in self {
      if _test(item_) {
        return Some(item_)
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
    for item_ in self {
      mut placed: List[T] = empty_list()
      mut done := false
      for other in made {
        if !done && _less(item_, other) {
          mut placed.push(item_)
          done = true
        }
        mut placed.push(other)
      }
      if !done {
        mut placed.push(item_)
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
    Some(
      value_of(
        runtime_load(address: word_of(self.buffer), offset: self.length + 1),
      ),
    )
  }
  pub fn reversed(self) -> List[T] {
    mut made: List[T] = empty_list()
    mut at := self.length
    while at > 0 {
      at -= 1
      mut made.push(
        value_of(runtime_load(address: word_of(self.buffer), offset: at + 2)),
      )
    }
    made
  }
  /// The first `count` items, or all of them when there are fewer.
  pub fn take(self, _count: Int) -> List[T] {
    self.slice(from: 0, to: _count)
  }
  /// The items after the first `count`.
  pub fn drop(self, _count: Int) -> List[T] {
    self.slice(from: _count, to: self.len())
  }
  /// The items from `from` up to `to`, both kept inside the list.
  pub fn slice(self, from, to: Int) -> List[T] {
    mut from_ := int_word(from)
    mut to_ := int_word(to)
    if from_ < 0 {
      from_ = 0
    }
    if to_ > self.length {
      to_ = self.length
    }
    mut made: List[T] = empty_list()
    while from_ < to_ {
      mut made.push(
        value_of(runtime_load(address: word_of(self.buffer), offset: from_ + 2)),
      )
      from_ += 1
    }
    made
  }
  pub fn contains(self, _item: T) -> Bool {
    for other in self {
      if same_value(left: other, right: _item) {
        return true
      }
    }
    false
  }
  /// Each item with its index.
  pub fn enumerate(self) -> List[(Int, T)] {
    mut made: List[(Int, T)] = empty_list()
    mut at := 0
    for item_ in self {
      mut made.push((at, item_))
      at += 1
    }
    made
  }
  /// Each item with the item of `other` at its index, as far as both lists go.
  pub fn zip[U](self, _other: List[U]) -> List[(T, U)] {
    mut made: List[(T, U)] = empty_list()
    mut at := 0
    for item_ in self {
      match _other.get(at) {
        Some(second) => {
          mut made.push((item_, second))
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
    mut self.put(index: key, item: value)
  }
}

impl[T] Index[s8, T] for List[T] {
  fn at(self, key: s8) -> T {
    self.item(int_of(word_of(key)))
  }
  fn set(mut self, key: s8, value: T) {
    mut self.put(index: int_of(word_of(key)), item: value)
  }
}

impl[T] Index[u8, T] for List[T] {
  fn at(self, key: u8) -> T {
    self.item(int_of(word_of(key)))
  }
  fn set(mut self, key: u8, value: T) {
    mut self.put(index: int_of(word_of(key)), item: value)
  }
}

impl[T] Index[s16, T] for List[T] {
  fn at(self, key: s16) -> T {
    self.item(int_of(word_of(key)))
  }
  fn set(mut self, key: s16, value: T) {
    mut self.put(index: int_of(word_of(key)), item: value)
  }
}

impl[T] Index[u16, T] for List[T] {
  fn at(self, key: u16) -> T {
    self.item(int_of(word_of(key)))
  }
  fn set(mut self, key: u16, value: T) {
    mut self.put(index: int_of(word_of(key)), item: value)
  }
}

impl[T] Index[s32, T] for List[T] {
  fn at(self, key: s32) -> T {
    self.item(int_of(word_of(key)))
  }
  fn set(mut self, key: s32, value: T) {
    mut self.put(index: int_of(word_of(key)), item: value)
  }
}

impl[T] Index[u32, T] for List[T] {
  fn at(self, key: u32) -> T {
    self.item(int_of(word_of(key)))
  }
  fn set(mut self, key: u32, value: T) {
    mut self.put(index: int_of(word_of(key)), item: value)
  }
}

impl[T] Index[s64, T] for List[T] {
  fn at(self, key: s64) -> T {
    self.item(int_of(word_of(key)))
  }
  fn set(mut self, key: s64, value: T) {
    mut self.put(index: int_of(word_of(key)), item: value)
  }
}

impl[T] Index[u64, T] for List[T] {
  fn at(self, key: u64) -> T {
    self.item(int_of(word_of(key)))
  }
  fn set(mut self, key: u64, value: T) {
    mut self.put(index: int_of(word_of(key)), item: value)
  }
}

impl[T] Index[Range[Int], List[T]] for List[T] {
  fn at(self, key: Range[Int]) -> List[T] {
    self.slice(from: key.start, to: key.end)
  }
  fn set(mut self, key: Range[Int], value: List[T]) {
    self = self.slice(from: 0, to: key.start)
      + value
      + self.slice(from: key.end, to: self.len())
  }
}

impl[T] Add for List[T] {
  fn add(self, other: List[T]) -> List[T] {
    mut made := copied(
      list: self,
      count: self.length,
      room: self.length + other.length,
    )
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
    int_of(place_of(keys: self.held_keys, slots: self.table, key: _key))
  }
  pub fn get(self, _key: K) -> Option[V] {
    self.held_values.get(self.place(_key))
  }
  pub fn contains(self, _key: K) -> Bool {
    self.place(_key) >= 0
  }
  /// Sets a key's value, adding the key when the dict lacks it.
  pub fn insert(mut self, key: K, value: V) {
    at := self.place(key)
    if at >= 0 {
      mut self.held_values.put(index: at, item: value)
    } else {
      table := table_with_room(keys: self.held_keys, table: self.table)
      fill_slot(slots: table, hash: hash_of(key), index: self.held_keys.length)
      mut self.held_keys.push(key)
      mut self.held_values.push(value)
      mut self.table = table
    }
  }
  /// A copy with one entry set.
  pub fn inserted(self, key: K, value: V) -> Dict[K, V] {
    mut made := self
    mut made.insert(key, value)
    made
  }
  pub fn remove(mut self, _key: K) {
    at := self.place(_key)
    if at >= 0 {
      mut keys := self.held_keys
      mut values := self.held_values
      mut keys.remove(at)
      mut values.remove(at)
      self = DictOf {
        held_keys: keys,
        held_values: values,
        table: table_with_room(keys, table: value_of(0)),
      }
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
    place_of(keys: self.items, slots: self.table, key: _item) >= 0
  }
  pub fn insert(mut self, _item: T) {
    if place_of(keys: self.items, slots: self.table, key: _item) < 0 {
      table := table_with_room(keys: self.items, table: self.table)
      fill_slot(slots: table, hash: hash_of(_item), index: self.items.length)
      mut self.items.push(_item)
      mut self.table = table
    }
  }
  pub fn remove(mut self, _item: T) {
    self = set(
      self.items.filter(other -> !same_value(left: other, right: _item)),
    )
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
    set(self.items.filter(item -> _other.contains(item)))
  }
  /// The values of this set that `_other` lacks.
  pub fn difference(self, _other: Set[T]) -> Set[T] {
    set(self.items.filter(item -> !_other.contains(item)))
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
    mut at := 0
    for item in self {
      if !same_value(left: item, right: other.item(at)) {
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
    mut at := 0
    for key in self.held_keys {
      place := other.place(key)
      if place < 0
        || !same_value(
          left: self.held_values.item(at),
          right: other.held_values.item(place),
        ) {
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

impl Range[Int] {
  /// The number of integers in the range.
  pub fn len(self) -> Natural {
    if self.end < self.start {
      0
    } else {
      self.end - self.start
    }
  }
  /// Whether the range holds a number.
  pub fn contains(self, _number: Int) -> Bool {
    self.start <= _number < self.end
  }
  /// Whether a test holds of every number of the range.
  pub fn all(self, _test: (Int) -> Bool) -> Bool {
    for number in self {
      if !_test(number) {
        return false
      }
    }
    true
  }
  /// Whether a test holds of some number of the range.
  pub fn any(self, _test: (Int) -> Bool) -> Bool {
    for number in self {
      if _test(number) {
        return true
      }
    }
    false
  }
}

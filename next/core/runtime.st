//! The C runtime's declarations (SPEC.md 11.1, 12.12): what every built-in of core is written over. Each C function is an `extern c` with its contracts, and the function `runtime_…` of the same name wraps it for core's other modules. Every one takes and gives words, as compiled code holds values.
//! A C function that never returns (`strata_panic`, `strata_fail`, `strata_exit`) ensures `it != it`, a result no value meets: nothing after its call is reached.
//! This module refers to `core.numbers` for the word type `s64` and for `Int`, and to nothing that refers back to it.

/// A value as the word compiled code holds it.
pub fn word_of[T](_value: T) -> s64 {
  ?primitive
}

/// The value a word holds.
pub fn value_of[T](_word: s64) -> T {
  ?primitive
}

/// One more holder of a value, written by hand: for a value stored in raw memory. The backend gives its code; compiled without counting it does nothing.
pub fn retain[T](_value: T) {
  _ := word_of(_value)
}

/// One holder fewer of a value, written by hand: for a value taken out of raw memory. The backend gives its code; compiled without counting it does nothing.
pub fn release[T](_value: T) {
  _ := word_of(_value)
}

/// Whether one place holds a value's block, so that it can be changed where it is. The backend gives its code; compiled without counting it is never so.
pub fn held_once[T](_value: T) -> Bool {
  word_of(_value) != word_of(_value)
}

/// The value a word holds, with the count the word came with: what the runtime just made, or what was taken out of raw memory. The backend gives its code.
pub fn owned_of[T](_word: s64) -> T {
  value_of(_word)
}

extern c fn strata_free(_block: s64 where it != 0) -> s64

/// Gives back the memory of a block nothing holds.
pub fn runtime_free(_block: s64 where it != 0) -> s64 {
  strata_free(_block)
}

/// Whether two values of a type are equal: the type's `==`, which the backend finds for the type the code is compiled for.
pub fn same_value[T](left, right: T) -> Bool {
  ?primitive
}

/// A hash of a value, never negative: equal values have the same. The backend makes it from the value's type.
pub fn hash_of[T](_value: T) -> s64 {
  ?primitive
}

extern c fn strata_hash_mix(hash, word: s64) -> s64 where it >= 0

/// A hash and one more word, mixed into a hash.
pub fn runtime_hash_mix(hash, word: s64) -> s64 {
  strata_hash_mix(hash, word)
}

extern c fn strata_text_hash(_text: s64) -> s64 where it >= 0

/// A hash of a text's bytes.
pub fn runtime_text_hash(_text: s64) -> s64 {
  strata_text_hash(_text)
}

extern c fn strata_allocate(_words: s64 where it >= 0) -> s64 where it != 0

/// The address of a block of `words` zeroed words, held once.
pub fn runtime_allocate(_words: s64 where it >= 0) -> s64 {
  strata_allocate(_words)
}

extern c fn strata_panic(_message: s64) -> s64 where it != it

/// Stops the program with a message on standard error.
pub fn runtime_panic(_message: s64) -> s64 {
  strata_panic(_message)
}

extern c fn strata_fail(_code: s64) -> s64 where it != it

/// Stops the program with the message of a code: 1 an index outside a list, 2 a byte offset outside a text, 3 a slice outside a text, 4 a key a dict does not have.
pub fn runtime_fail(_code: s64) -> s64 {
  strata_fail(_code)
}

extern c fn strata_exit(_code: s64) -> s64 where it != it

/// Ends the program with an exit code.
pub fn runtime_exit(_code: s64) -> s64 {
  strata_exit(_code)
}

extern c fn strata_load(
  address: s64 where it != 0,
  offset: s64 where it >= 0,
) -> s64

/// The word at `address` plus `offset` words.
pub fn runtime_load(
  address: s64 where it != 0,
  offset: s64 where it >= 0,
) -> s64 {
  strata_load(address, offset)
}

extern c fn strata_store(
  address: s64 where it != 0,
  offset: s64 where it >= 0,
  value: s64,
) -> s64

pub fn runtime_store(
  address: s64 where it != 0,
  offset: s64 where it >= 0,
  value: s64,
) -> s64 {
  strata_store(address, offset, value)
}

extern c fn strata_load_byte(
  address: s64 where it != 0,
  offset: s64 where it >= 0,
) -> s64 where 0 <= it <= 255

/// The byte at `address` plus `offset` bytes.
pub fn runtime_load_byte(
  address: s64 where it != 0,
  offset: s64 where it >= 0,
) -> s64 {
  strata_load_byte(address, offset)
}

extern c fn strata_store_byte(
  address: s64 where it != 0,
  offset: s64 where it >= 0,
  value: s64 where 0 <= it <= 255,
) -> s64

pub fn runtime_store_byte(
  address: s64 where it != 0,
  offset: s64 where it >= 0,
  value: s64 where 0 <= it <= 255,
) -> s64 {
  strata_store_byte(address, offset, value)
}

extern c fn strata_copy_bytes(to, from: s64, count: s64 where it >= 0) -> s64

pub fn runtime_copy_bytes(to, from: s64, count: s64 where it >= 0) -> s64 {
  strata_copy_bytes(to, from, count)
}

extern c fn strata_copy_words(to, from: s64, count: s64 where it >= 0) -> s64

pub fn runtime_copy_words(to, from: s64, count: s64 where it >= 0) -> s64 {
  strata_copy_words(to, from, count)
}

extern c fn strata_write(
  descriptor, address: s64,
  length: s64 where it >= 0,
) -> s64
  ensures it <= length

/// Writes `length` bytes at `address` to a descriptor: the count written, or -1.
pub fn runtime_write(
  descriptor, address: s64,
  length: s64 where it >= 0,
) -> s64 {
  strata_write(descriptor, address, length)
}

extern c fn strata_integer_add(left, right, bits_, signed: s64) -> s64

pub fn runtime_integer_add(left, right, bits_, signed: s64) -> s64 {
  strata_integer_add(left, right, bits_, signed)
}

extern c fn strata_integer_sub(left, right, bits_, signed: s64) -> s64

pub fn runtime_integer_sub(left, right, bits_, signed: s64) -> s64 {
  strata_integer_sub(left, right, bits_, signed)
}

extern c fn strata_integer_mul(left, right, bits_, signed: s64) -> s64

pub fn runtime_integer_mul(left, right, bits_, signed: s64) -> s64 {
  strata_integer_mul(left, right, bits_, signed)
}

extern c fn strata_integer_div(left, right, bits_, signed: s64) -> s64

pub fn runtime_integer_div(left, right, bits_, signed: s64) -> s64 {
  strata_integer_div(left, right, bits_, signed)
}

extern c fn strata_integer_rem(left, right, bits_, signed: s64) -> s64

pub fn runtime_integer_rem(left, right, bits_, signed: s64) -> s64 {
  strata_integer_rem(left, right, bits_, signed)
}

extern c fn strata_integer_pow(base, exponent, bits_, signed: s64) -> s64

pub fn runtime_integer_pow(base, exponent, bits_, signed: s64) -> s64 {
  strata_integer_pow(base, exponent, bits_, signed)
}

extern c fn strata_integer_neg(value, bits_, signed: s64) -> s64

pub fn runtime_integer_neg(value, bits_, signed: s64) -> s64 {
  strata_integer_neg(value, bits_, signed)
}

extern c fn strata_integer_and(left, right: s64) -> s64

pub fn runtime_integer_and(left, right: s64) -> s64 {
  strata_integer_and(left, right)
}

extern c fn strata_integer_or(left, right: s64) -> s64

pub fn runtime_integer_or(left, right: s64) -> s64 {
  strata_integer_or(left, right)
}

extern c fn strata_integer_xor(left, right: s64) -> s64

pub fn runtime_integer_xor(left, right: s64) -> s64 {
  strata_integer_xor(left, right)
}

extern c fn strata_integer_shl(value, count, bits_, signed: s64) -> s64

pub fn runtime_integer_shl(value, count, bits_, signed: s64) -> s64 {
  strata_integer_shl(value, count, bits_, signed)
}

extern c fn strata_integer_shr(value, count, bits_, signed: s64) -> s64

pub fn runtime_integer_shr(value, count, bits_, signed: s64) -> s64 {
  strata_integer_shr(value, count, bits_, signed)
}

extern c fn strata_integer_wrapping_add(left, right, bits_, signed: s64) -> s64

pub fn runtime_integer_wrapping_add(left, right, bits_, signed: s64) -> s64 {
  strata_integer_wrapping_add(left, right, bits_, signed)
}

extern c fn strata_integer_wrapping_sub(left, right, bits_, signed: s64) -> s64

pub fn runtime_integer_wrapping_sub(left, right, bits_, signed: s64) -> s64 {
  strata_integer_wrapping_sub(left, right, bits_, signed)
}

extern c fn strata_integer_wrapping_mul(left, right, bits_, signed: s64) -> s64

pub fn runtime_integer_wrapping_mul(left, right, bits_, signed: s64) -> s64 {
  strata_integer_wrapping_mul(left, right, bits_, signed)
}

extern c fn strata_integer_less(
  left, right, signed: s64,
) -> s64 where it == 0 || it == 1

/// 1 when `left < right`, else 0.
pub fn runtime_integer_less(left, right, signed: s64) -> s64 {
  strata_integer_less(left, right, signed)
}

extern c fn strata_integer_less_or_equal(
  left, right, signed: s64,
) -> s64 where it == 0 || it == 1

pub fn runtime_integer_less_or_equal(left, right, signed: s64) -> s64 {
  strata_integer_less_or_equal(left, right, signed)
}

extern c fn strata_equal_words(left, right: s64) -> s64 where it == 0 || it == 1

/// 1 when two words are the same, else 0.
pub fn runtime_equal_words(left, right: s64) -> s64 {
  strata_equal_words(left, right)
}

extern c fn strata_integer_fits(
  value, from_signed, bits_, to_signed: s64,
) -> s64 where it == 0 || it == 1

/// 1 when an integer of a type (signed or not) fits a type of `bits` bits, else 0.
pub fn runtime_integer_fits(value, from_signed, bits_, to_signed: s64) -> s64 {
  strata_integer_fits(value, from_signed, bits_, to_signed)
}

extern c fn strata_integer_text(value, signed: s64) -> s64

/// An integer's decimal text.
pub fn runtime_integer_text(value, signed: s64) -> s64 {
  strata_integer_text(value, signed)
}

extern c pure fn strata_text_address(_text: s64) -> s64

/// The address of a text's bytes.
pub fn runtime_text_address(_text: s64) -> s64 {
  strata_text_address(_text)
}

extern c pure fn strata_text_length(_text: s64) -> s64 where it >= 0

pub fn runtime_text_length(_text: s64) -> s64 {
  strata_text_length(_text)
}

extern c fn strata_text_new(_length: s64 where it >= 0) -> s64 where it != 0

/// A new text of `length` zero bytes, to fill before anything reads it.
pub fn runtime_text_new(_length: s64 where it >= 0) -> s64 {
  strata_text_new(_length)
}

extern c fn strata_text_equal(left, right: s64) -> s64 where it == 0 || it == 1

pub fn runtime_text_equal(left, right: s64) -> s64 {
  strata_text_equal(left, right)
}

extern c fn strata_text_compare(left, right: s64) -> s64 where -1 <= it <= 1

/// -1, 0 or 1: the order of two texts by their bytes.
pub fn runtime_text_compare(left, right: s64) -> s64 {
  strata_text_compare(left, right)
}

extern c fn strata_text_find(
  text, part: s64,
  from: s64 where it >= 0,
) -> s64 where it >= -1

/// The offset of the first `part` in `text` at or after `from`, or -1.
pub fn runtime_text_find(text, part: s64, from: s64 where it >= 0) -> s64 {
  strata_text_find(text, part, from)
}

extern c fn strata_print_line(_text: s64) -> s64

pub fn runtime_print_line(_text: s64) -> s64 {
  strata_print_line(_text)
}

extern c fn strata_last_error() -> s64

/// The text of why the last file operation failed.
pub fn runtime_last_error() -> s64 {
  strata_last_error()
}

extern c fn strata_read_file(_path: s64) -> s64

/// The text of a file, or 0.
pub fn runtime_read_file(_path: s64) -> s64 {
  strata_read_file(_path)
}

extern c fn strata_write_file(path, text: s64) -> s64 where it == 0 || it == 1

/// 1, or 0 when the file can't be written.
pub fn runtime_write_file(path, text: s64) -> s64 {
  strata_write_file(path, text)
}

extern c fn strata_argument_count() -> s64 where it >= 0

pub fn runtime_argument_count() -> s64 {
  strata_argument_count()
}

extern c fn strata_argument(_index: s64 where it >= 0) -> s64

pub fn runtime_argument(_index: s64 where it >= 0) -> s64 {
  strata_argument(_index)
}

extern c fn strata_is_folder(_path: s64) -> s64 where it == 0 || it == 1

pub fn runtime_is_folder(_path: s64) -> s64 {
  strata_is_folder(_path)
}

extern c fn strata_list_folder(_path: s64) -> s64 where it >= -1

/// Reads a folder's entry names, sorted: how many, or -1.
pub fn runtime_list_folder(_path: s64) -> s64 {
  strata_list_folder(_path)
}

extern c fn strata_folder_entry(_index: s64 where it >= 0) -> s64

pub fn runtime_folder_entry(_index: s64 where it >= 0) -> s64 {
  strata_folder_entry(_index)
}

extern c fn strata_run_argument(_text: s64) -> s64

/// Gives the next of a program's name and arguments, before `runtime_run`.
pub fn runtime_run_argument(_text: s64) -> s64 {
  strata_run_argument(_text)
}

extern c fn strata_run(_input: s64) -> s64 where it >= -1

/// Runs the program whose name and arguments were given, with a text as its standard input: its exit code, or -1 when it can't be started.
pub fn runtime_run(_input: s64) -> s64 {
  strata_run(_input)
}

extern c fn strata_run_output() -> s64

/// What the last program run wrote to its standard output.
pub fn runtime_run_output() -> s64 {
  strata_run_output()
}

extern c fn strata_run_errors() -> s64

/// What the last program run wrote to its standard error.
pub fn runtime_run_errors() -> s64 {
  strata_run_errors()
}

extern c fn strata_run_folder(_folder: s64) -> s64

/// The folder the next program runs in; an empty text is the current one.
pub fn runtime_run_folder(_folder: s64) -> s64 {
  strata_run_folder(_folder)
}

extern c fn strata_print_error_line(_text: s64) -> s64

/// Writes a text and a newline to standard error.
pub fn runtime_print_error_line(_text: s64) -> s64 {
  strata_print_error_line(_text)
}

extern c fn strata_environment(_name: s64) -> s64

/// The value of an environment variable, or 0 when it is not set.
pub fn runtime_environment(_name: s64) -> s64 {
  strata_environment(_name)
}

extern c fn strata_file_exists(_path: s64) -> s64

/// 1 when something is at a path, else 0.
pub fn runtime_file_exists(_path: s64) -> s64 {
  strata_file_exists(_path)
}

extern c fn strata_remove_file(_path: s64) -> s64

/// 1, or 0 when the file can't be removed.
pub fn runtime_remove_file(_path: s64) -> s64 {
  strata_remove_file(_path)
}

extern c fn strata_rename_file(from, to: s64) -> s64

/// 1, or 0 when the file can't be put in the other's place.
pub fn runtime_rename_file(from, to: s64) -> s64 {
  strata_rename_file(from, to)
}

extern c fn strata_make_folder(_path: s64) -> s64

/// Makes a folder and the missing ones above it: 1, or 0.
pub fn runtime_make_folder(_path: s64) -> s64 {
  strata_make_folder(_path)
}

extern c fn strata_int_word(_value: s64) -> s64

/// The word of an `Int` that fits 64 bits; a panic for one that doesn't.
pub fn int_word(_value: Int) -> s64 {
  strata_int_word(word_of(_value))
}

extern c fn strata_int_from_word(value, signed: s64) -> s64

/// The `Int` of a signed word.
pub fn int_of(_word: s64) -> Int {
  owned_of(strata_int_from_word(value: _word, signed: 1))
}

extern c fn strata_int_text(_value: s64) -> s64

/// An `Int`'s decimal text.
pub fn runtime_int_text(_value: s64) -> s64 {
  strata_int_text(_value)
}

extern c fn strata_utf8_fault(_text: s64) -> s64 where it >= -1

/// The offset of the first byte of a text that is not UTF-8, or -1.
pub fn runtime_utf8_fault(_text: s64) -> s64 {
  strata_utf8_fault(_text)
}

extern c fn strata_read_line() -> s64

/// The next line of standard input without its end, or 0 at the end.
pub fn runtime_read_line() -> s64 {
  strata_read_line()
}

extern c fn strata_task_carriers() -> s64 where it >= 1

/// The number of carriers.
pub fn runtime_task_carriers() -> s64 {
  strata_task_carriers()
}

extern c fn strata_scope_begin() -> s64 where it != 0

/// Opens a scope in the running task: its handle.
pub fn runtime_scope_begin() -> s64 {
  strata_scope_begin()
}

extern c blocking fn strata_scope_end(_scope: s64) -> s64

/// Waits until every task spawned in a scope has ended, and closes it.
pub fn runtime_scope_end(_scope: s64) -> s64 {
  strata_scope_end(_scope)
}

extern c fn strata_task_spawn(
  scope_: s64 where it != 0,
  body, captures: s64,
  stack: s64 where it >= 0,
  placement, supervised_: s64,
) -> s64 where it != 0

/// Starts a task in a scope: `body` is the address of its code, `captures` the word of its captured values, `stack` its stack's size in bytes or 0 for the program's, `placement` -1 anywhere, -2 here, -3 a thread of its own, else a carrier's number, `supervised` 1 or 0. Gives the task's handle.
pub fn runtime_task_spawn(
  scope_, body, captures, stack, placement, supervised_: s64,
) -> s64 {
  strata_task_spawn(scope_, body, captures, stack, placement, supervised_)
}

extern c blocking fn strata_task_await(_task: s64 where it != 0) -> s64

/// Waits for a task and gives its value's word, copied into the waiting task. For a supervised task: 1 when it panicked, else 0, its value or its panic then read with `runtime_task_result`.
pub fn runtime_task_await(_task: s64) -> s64 {
  strata_task_await(_task)
}

extern c fn strata_task_result(_task: s64 where it != 0) -> s64

/// The word of a supervised task's value, or of its panic's message, after `runtime_task_await`.
pub fn runtime_task_result(_task: s64) -> s64 {
  strata_task_result(_task)
}

extern c fn strata_task_cancel(_task: s64 where it != 0) -> s64

/// Asks a task to stop at its next cancellation point.
pub fn runtime_task_cancel(_task: s64) -> s64 {
  strata_task_cancel(_task)
}

extern c fn strata_channel_new(
  _capacity: s64 where it >= 0,
) -> s64 where it != 0

/// A channel with room for `capacity` values: its handle, held once as a sender and once as a receiver.
pub fn runtime_channel_new(_capacity: s64) -> s64 {
  strata_channel_new(_capacity)
}

extern c blocking fn strata_channel_send(
  channel: s64 where it != 0,
  value: s64,
) -> s64 where it == 0 || it == 1

/// Waits until a value is taken or there is room: 0 when it was sent, 1 when no receiver is left.
pub fn runtime_channel_send(channel, value: s64) -> s64 {
  strata_channel_send(channel, value)
}

extern c blocking fn strata_channel_receive(
  _channel: s64 where it != 0,
) -> s64 where it == 0 || it == 1

/// Waits for a value: 1 when one was taken, which `runtime_channel_received` gives, 0 when every sender is closed and nothing is left.
pub fn runtime_channel_receive(_channel: s64) -> s64 {
  strata_channel_receive(_channel)
}

extern c fn strata_channel_received(_channel: s64 where it != 0) -> s64

/// The word of the value the running task last took from a channel.
pub fn runtime_channel_received(_channel: s64) -> s64 {
  strata_channel_received(_channel)
}

extern c fn strata_sender_close(_channel: s64 where it != 0) -> s64

/// Closes the running task's copy of a channel's sender.
pub fn runtime_sender_close(_channel: s64) -> s64 {
  strata_sender_close(_channel)
}

extern c fn strata_select_begin() -> s64

/// Starts a `select` in the running task.
pub fn runtime_select_begin() -> s64 {
  strata_select_begin()
}

extern c fn strata_select_receive(_channel: s64 where it != 0) -> s64

/// Adds an arm that receives from a channel: the arm's number, from 0.
pub fn runtime_select_receive(_channel: s64) -> s64 {
  strata_select_receive(_channel)
}

extern c fn strata_select_send(channel: s64 where it != 0, value: s64) -> s64

/// Adds an arm that sends a value on a channel: the arm's number.
pub fn runtime_select_send(channel, value: s64) -> s64 {
  strata_select_send(channel, value)
}

extern c fn strata_select_deadline(_at: s64) -> s64

/// Adds an arm that is ready at a time of its clock, in nanoseconds: the arm's number.
pub fn runtime_select_deadline(_at: s64) -> s64 {
  strata_select_deadline(_at)
}

extern c blocking fn strata_select_wait() -> s64 where it >= 0

/// Waits until an arm is ready and carries its operation out: the arm's number. A receive's value is read with `runtime_channel_received`, its end and a send's outcome with `runtime_select_outcome`.
pub fn runtime_select_wait() -> s64 {
  strata_select_wait()
}

extern c fn strata_select_outcome() -> s64 where it == 0 || it == 1

/// For the arm a `select` carried out: 0 when a value was taken or sent, 1 when the channel had ended or no receiver was left.
pub fn runtime_select_outcome() -> s64 {
  strata_select_outcome()
}

extern c blocking fn strata_race_wait(
  tasks: s64,
  count: s64 where it >= 1,
) -> s64 where it >= 0
  ensures it < count

/// Waits for the first of `count` tasks (their handles at `tasks`) to end, cancels the others and waits until each has stopped: the winner's place.
pub fn runtime_race_wait(tasks, count: s64) -> s64 {
  strata_race_wait(tasks, count)
}

extern c fn strata_arena_begin() -> s64 where it != 0

/// Opens an arena in the running task: what is made until its end goes into it.
pub fn runtime_arena_begin() -> s64 {
  strata_arena_begin()
}

extern c fn strata_arena_end(arena_: s64 where it != 0, result: s64) -> s64

/// Ends an arena: its result's word copied out, and its region freed.
pub fn runtime_arena_end(arena_, result: s64) -> s64 {
  strata_arena_end(arena_, result)
}

extern c fn strata_freeze(_value: s64) -> s64

/// A value's word copied once into a frozen region: the frozen word.
pub fn runtime_freeze(_value: s64) -> s64 {
  strata_freeze(_value)
}

extern c fn strata_frozen_end(_value: s64) -> s64

/// Frees the frozen region of a frozen word.
pub fn runtime_frozen_end(_value: s64) -> s64 {
  strata_frozen_end(_value)
}

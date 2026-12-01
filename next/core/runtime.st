//! The C runtime's declarations (SPEC.md 11.1, 12.12): what every built-in of core is written over. Each C function is an `extern c` with its contracts, and the function `runtime_…` of the same name wraps it for core's other modules. Every one takes and gives words, as compiled code holds values.
//! A C function that never returns (`strata_panic`, `strata_fail`, `strata_exit`) ensures `it != it`, a result no value meets: nothing after its call is reached.
//! This module refers to `core.numbers` for the word type `s64` and for `Int`, and to nothing that refers back to it.

/// A value as the word compiled code holds it.
pub fn word_of[T](_value: T) -> s64 { ?primitive }

/// The value a word holds.
pub fn value_of[T](_word: s64) -> T { ?primitive }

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

extern c fn strata_free(_block: s64) -> s64
  requires _block != 0

/// Gives back the memory of a block nothing holds.
pub fn runtime_free(_block: s64) -> s64
  requires _block != 0 {
  strata_free(_block)
}

/// Whether two values of a type are equal: the type's `==`, which the backend finds for the type the code is compiled for.
pub fn same_value[T](_left: T, _right: T) -> Bool { ?primitive }

/// A hash of a value, never negative: equal values have the same. The backend makes it from the value's type.
pub fn hash_of[T](_value: T) -> s64 { ?primitive }

extern c fn strata_hash_mix(_hash: s64, _word: s64) -> s64
  ensures it >= 0

/// A hash and one more word, mixed into a hash.
pub fn runtime_hash_mix(_hash: s64, _word: s64) -> s64 {
  strata_hash_mix(_hash, _word)
}

extern c fn strata_text_hash(_text: s64) -> s64
  ensures it >= 0

/// A hash of a text's bytes.
pub fn runtime_text_hash(_text: s64) -> s64 {
  strata_text_hash(_text)
}

extern c fn strata_allocate(_words: s64) -> s64
  requires _words >= 0
  ensures it != 0

/// The address of a block of `words` zeroed words, held once.
pub fn runtime_allocate(_words: s64) -> s64
  requires _words >= 0 {
  strata_allocate(_words)
}

extern c fn strata_panic(_message: s64) -> s64
  ensures it != it

/// Stops the program with a message on standard error.
pub fn runtime_panic(_message: s64) -> s64 {
  strata_panic(_message)
}

extern c fn strata_fail(_code: s64) -> s64
  ensures it != it

/// Stops the program with the message of a code: 1 an index outside a list, 2 a byte offset outside a text, 3 a slice outside a text, 4 a key a dict does not have.
pub fn runtime_fail(_code: s64) -> s64 {
  strata_fail(_code)
}

extern c fn strata_exit(_code: s64) -> s64
  ensures it != it

/// Ends the program with an exit code.
pub fn runtime_exit(_code: s64) -> s64 {
  strata_exit(_code)
}

extern c fn strata_load(_address: s64, _offset: s64) -> s64
  requires _address != 0 && _offset >= 0

/// The word at `address` plus `offset` words.
pub fn runtime_load(_address: s64, _offset: s64) -> s64
  requires _address != 0 && _offset >= 0 {
  strata_load(_address, _offset)
}

extern c fn strata_store(_address: s64, _offset: s64, _value: s64) -> s64
  requires _address != 0 && _offset >= 0

pub fn runtime_store(_address: s64, _offset: s64, _value: s64) -> s64
  requires _address != 0 && _offset >= 0 {
  strata_store(_address, _offset, _value)
}

extern c fn strata_load_byte(_address: s64, _offset: s64) -> s64
  requires _address != 0 && _offset >= 0
  ensures 0 <= it && it <= 255

/// The byte at `address` plus `offset` bytes.
pub fn runtime_load_byte(_address: s64, _offset: s64) -> s64
  requires _address != 0 && _offset >= 0 {
  strata_load_byte(_address, _offset)
}

extern c fn strata_store_byte(_address: s64, _offset: s64, _value: s64) -> s64
  requires _address != 0 && _offset >= 0 && 0 <= _value && _value <= 255

pub fn runtime_store_byte(_address: s64, _offset: s64, _value: s64) -> s64
  requires _address != 0 && _offset >= 0 && 0 <= _value && _value <= 255 {
  strata_store_byte(_address, _offset, _value)
}

extern c fn strata_copy_bytes(_to: s64, _from: s64, _count: s64) -> s64
  requires _count >= 0

pub fn runtime_copy_bytes(_to: s64, _from: s64, _count: s64) -> s64
  requires _count >= 0 {
  strata_copy_bytes(_to, _from, _count)
}

extern c fn strata_copy_words(_to: s64, _from: s64, _count: s64) -> s64
  requires _count >= 0

pub fn runtime_copy_words(_to: s64, _from: s64, _count: s64) -> s64
  requires _count >= 0 {
  strata_copy_words(_to, _from, _count)
}

extern c fn strata_write(_descriptor: s64, _address: s64, _length: s64) -> s64
  requires _length >= 0
  ensures it <= _length

/// Writes `length` bytes at `address` to a descriptor: the count written, or -1.
pub fn runtime_write(_descriptor: s64, _address: s64, _length: s64) -> s64
  requires _length >= 0 {
  strata_write(_descriptor, _address, _length)
}

extern c fn strata_integer_add(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_add(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_add(_left, _right, _bits, _signed)
}

extern c fn strata_integer_sub(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_sub(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_sub(_left, _right, _bits, _signed)
}

extern c fn strata_integer_mul(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_mul(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_mul(_left, _right, _bits, _signed)
}

extern c fn strata_integer_div(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_div(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_div(_left, _right, _bits, _signed)
}

extern c fn strata_integer_rem(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_rem(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_rem(_left, _right, _bits, _signed)
}

extern c fn strata_integer_pow(_base: s64, _exponent: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_pow(_base: s64, _exponent: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_pow(_base, _exponent, _bits, _signed)
}

extern c fn strata_integer_neg(_value: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_neg(_value: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_neg(_value, _bits, _signed)
}

extern c fn strata_integer_and(_left: s64, _right: s64) -> s64

pub fn runtime_integer_and(_left: s64, _right: s64) -> s64 {
  strata_integer_and(_left, _right)
}

extern c fn strata_integer_or(_left: s64, _right: s64) -> s64

pub fn runtime_integer_or(_left: s64, _right: s64) -> s64 {
  strata_integer_or(_left, _right)
}

extern c fn strata_integer_xor(_left: s64, _right: s64) -> s64

pub fn runtime_integer_xor(_left: s64, _right: s64) -> s64 {
  strata_integer_xor(_left, _right)
}

extern c fn strata_integer_shl(_value: s64, _count: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_shl(_value: s64, _count: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_shl(_value, _count, _bits, _signed)
}

extern c fn strata_integer_shr(_value: s64, _count: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_shr(_value: s64, _count: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_shr(_value, _count, _bits, _signed)
}

extern c fn strata_integer_wrapping_add(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_wrapping_add(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_wrapping_add(_left, _right, _bits, _signed)
}

extern c fn strata_integer_wrapping_sub(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_wrapping_sub(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_wrapping_sub(_left, _right, _bits, _signed)
}

extern c fn strata_integer_wrapping_mul(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64

pub fn runtime_integer_wrapping_mul(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 {
  strata_integer_wrapping_mul(_left, _right, _bits, _signed)
}

extern c fn strata_integer_less(_left: s64, _right: s64, _signed: s64) -> s64
  ensures it == 0 || it == 1

/// 1 when `left < right`, else 0.
pub fn runtime_integer_less(_left: s64, _right: s64, _signed: s64) -> s64 {
  strata_integer_less(_left, _right, _signed)
}

extern c fn strata_integer_less_or_equal(_left: s64, _right: s64, _signed: s64) -> s64
  ensures it == 0 || it == 1

pub fn runtime_integer_less_or_equal(_left: s64, _right: s64, _signed: s64) -> s64 {
  strata_integer_less_or_equal(_left, _right, _signed)
}

extern c fn strata_equal_words(_left: s64, _right: s64) -> s64
  ensures it == 0 || it == 1

/// 1 when two words are the same, else 0.
pub fn runtime_equal_words(_left: s64, _right: s64) -> s64 {
  strata_equal_words(_left, _right)
}

extern c fn strata_integer_fits(_value: s64, _from_signed: s64, _bits: s64, _to_signed: s64) -> s64
  ensures it == 0 || it == 1

/// 1 when an integer of a type (signed or not) fits a type of `bits` bits, else 0.
pub fn runtime_integer_fits(_value: s64, _from_signed: s64, _bits: s64, _to_signed: s64) -> s64 {
  strata_integer_fits(_value, _from_signed, _bits, _to_signed)
}

extern c fn strata_integer_text(_value: s64, _signed: s64) -> s64

/// An integer's decimal text.
pub fn runtime_integer_text(_value: s64, _signed: s64) -> s64 {
  strata_integer_text(_value, _signed)
}

extern c pure fn strata_text_address(_text: s64) -> s64

/// The address of a text's bytes.
pub fn runtime_text_address(_text: s64) -> s64 {
  strata_text_address(_text)
}

extern c pure fn strata_text_length(_text: s64) -> s64
  ensures it >= 0

pub fn runtime_text_length(_text: s64) -> s64 {
  strata_text_length(_text)
}

extern c fn strata_text_new(_length: s64) -> s64
  requires _length >= 0
  ensures it != 0

/// A new text of `length` zero bytes, to fill before anything reads it.
pub fn runtime_text_new(_length: s64) -> s64
  requires _length >= 0 {
  strata_text_new(_length)
}

extern c fn strata_text_equal(_left: s64, _right: s64) -> s64
  ensures it == 0 || it == 1

pub fn runtime_text_equal(_left: s64, _right: s64) -> s64 {
  strata_text_equal(_left, _right)
}

extern c fn strata_text_compare(_left: s64, _right: s64) -> s64
  ensures -1 <= it && it <= 1

/// -1, 0 or 1: the order of two texts by their bytes.
pub fn runtime_text_compare(_left: s64, _right: s64) -> s64 {
  strata_text_compare(_left, _right)
}

extern c fn strata_text_find(_text: s64, _part: s64, _from: s64) -> s64
  requires _from >= 0
  ensures it >= -1

/// The offset of the first `part` in `text` at or after `from`, or -1.
pub fn runtime_text_find(_text: s64, _part: s64, _from: s64) -> s64
  requires _from >= 0 {
  strata_text_find(_text, _part, _from)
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

extern c fn strata_write_file(_path: s64, _text: s64) -> s64
  ensures it == 0 || it == 1

/// 1, or 0 when the file can't be written.
pub fn runtime_write_file(_path: s64, _text: s64) -> s64 {
  strata_write_file(_path, _text)
}

extern c fn strata_argument_count() -> s64
  ensures it >= 0

pub fn runtime_argument_count() -> s64 {
  strata_argument_count()
}

extern c fn strata_argument(_index: s64) -> s64
  requires _index >= 0

pub fn runtime_argument(_index: s64) -> s64
  requires _index >= 0 {
  strata_argument(_index)
}

extern c fn strata_is_folder(_path: s64) -> s64
  ensures it == 0 || it == 1

pub fn runtime_is_folder(_path: s64) -> s64 {
  strata_is_folder(_path)
}

extern c fn strata_list_folder(_path: s64) -> s64
  ensures it >= -1

/// Reads a folder's entry names, sorted: how many, or -1.
pub fn runtime_list_folder(_path: s64) -> s64 {
  strata_list_folder(_path)
}

extern c fn strata_folder_entry(_index: s64) -> s64
  requires _index >= 0

pub fn runtime_folder_entry(_index: s64) -> s64
  requires _index >= 0 {
  strata_folder_entry(_index)
}

extern c fn strata_run_argument(_text: s64) -> s64

/// Gives the next of a program's name and arguments, before `runtime_run`.
pub fn runtime_run_argument(_text: s64) -> s64 {
  strata_run_argument(_text)
}

extern c fn strata_run(_input: s64) -> s64
  ensures it >= -1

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

extern c fn strata_rename_file(_from: s64, _to: s64) -> s64

/// 1, or 0 when the file can't be put in the other's place.
pub fn runtime_rename_file(_from: s64, _to: s64) -> s64 {
  strata_rename_file(_from, _to)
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

extern c fn strata_int_from_word(_value: s64, _signed: s64) -> s64

/// The `Int` of a signed word.
pub fn int_of(_word: s64) -> Int {
  owned_of(strata_int_from_word(_word, 1))
}

extern c fn strata_int_text(_value: s64) -> s64

/// An `Int`'s decimal text.
pub fn runtime_int_text(_value: s64) -> s64 {
  strata_int_text(_value)
}

extern c fn strata_utf8_fault(_text: s64) -> s64
  ensures it >= -1

/// The offset of the first byte of a text that is not UTF-8, or -1.
pub fn runtime_utf8_fault(_text: s64) -> s64 {
  strata_utf8_fault(_text)
}

extern c fn strata_read_line() -> s64

/// The next line of standard input without its end, or 0 at the end.
pub fn runtime_read_line() -> s64 {
  strata_read_line()
}

// Tasks (SPEC.md 9, 10.3 to 10.5): the runtime's side is next/runtime/tasks.c. None of these is `blocking`: a wait of the runtime is a park of the running task (9.11), never a call on a helper thread.

extern c fn strata_task_carriers() -> s64
  ensures it >= 1

/// The number of carriers (SPEC.md 9.8): fixed when the program starts.
pub fn runtime_task_carriers() -> s64 {
  strata_task_carriers()
}

extern c fn strata_task_yield() -> s64
  ensures it == 0

/// Lets the carrier's other ready tasks run.
pub fn runtime_task_yield() -> s64 {
  strata_task_yield()
}

extern c fn strata_scope_begin() -> s64
  ensures it != 0

/// Opens a scope in the running task: its handle.
pub fn runtime_scope_begin() -> s64 {
  strata_scope_begin()
}

extern c fn strata_scope_end(_scope: s64) -> s64
  requires _scope != 0
  ensures it == 0

/// Waits until every task spawned in a scope has ended, and closes it (9.16 `scope_waits`). A park, never a helper thread's call.
pub fn runtime_scope_end(_scope: s64) -> s64 {
  strata_scope_end(_scope)
}

extern c fn strata_task_spawn(_scope: s64, _closure: s64, _result_copy: s64, _result_release: s64, _on_panic: s64, _stack: s64, _placement: s64, _supervised: s64) -> s64
  requires _closure != 0 && _stack >= 0 && _placement >= -3 && (_supervised == 0 || _supervised == 1)
  ensures it != 0

/// Starts a task that calls a closure of no parameter, copied for it. `scope` is the scope's handle, or 0 for the innermost one the running task has open. `result_copy` and `result_release` are the routines of the result's type (0 for a plain type); `on_panic` makes a supervised task's `Err` from a message and a trace (0 when it is not supervised); `stack` is the stack's size in bytes or 0 for the program's; `placement` is -1 anywhere, -2 here, -3 a thread of its own, else a carrier's number. Gives the task's handle, good until its scope ends.
pub fn runtime_task_spawn(_scope: s64, _closure: s64, _result_copy: s64, _result_release: s64, _on_panic: s64, _stack: s64, _placement: s64, _supervised: s64) -> s64 {
  strata_task_spawn(_scope, _closure, _result_copy, _result_release, _on_panic, _stack, _placement, _supervised)
}

extern c fn strata_task_await(_task: s64) -> s64
  requires _task != 0

/// Waits for a task: the word of its value, lent by the task's record, which holds it until its scope ends.
pub fn runtime_task_await(_task: s64) -> s64 {
  strata_task_await(_task)
}

extern c fn strata_task_cancel(_task: s64) -> s64
  requires _task != 0
  ensures it == 0

/// Asks a task to stop at its next cancellation point (9.5).
pub fn runtime_task_cancel(_task: s64) -> s64 {
  strata_task_cancel(_task)
}

extern c fn strata_race_begin() -> s64
  ensures it != 0

/// Opens the scope of a `race`: its arms are numbered from 0 as they are added.
pub fn runtime_race_begin() -> s64 {
  strata_race_begin()
}

extern c fn strata_race_deadline(_scope: s64, _at: s64) -> s64
  requires _scope != 0
  ensures it == 0

/// Adds an arm that wins at a time of the run's clock.
pub fn runtime_race_deadline(_scope: s64, _at: s64) -> s64 {
  strata_race_deadline(_scope, _at)
}

extern c fn strata_race_wait(_scope: s64) -> s64
  requires _scope != 0
  ensures it >= 0

/// The number of the first arm to end. Every other arm was cancelled and has stopped (9.16 `race_waits`).
pub fn runtime_race_wait(_scope: s64) -> s64 {
  strata_race_wait(_scope)
}

extern c fn strata_channel_new(_capacity: s64, _reply: s64) -> s64
  requires _capacity >= 0 && (_reply == 0 || _reply == 1)
  ensures it != 0

/// A channel with room for `capacity` values: its sender (a reply when `reply` is 1), held by the caller. Its receiver is `runtime_channel_receiver`'s.
pub fn runtime_channel_new(_capacity: s64, _reply: s64) -> s64 {
  strata_channel_new(_capacity, _reply)
}

extern c fn strata_channel_receiver() -> s64
  ensures it != 0

/// The receiver of the channel the running task just made, held by the caller.
pub fn runtime_channel_receiver() -> s64 {
  strata_channel_receiver()
}

extern c fn strata_channel_send(_sender: s64, _value: s64, _copy: s64) -> s64
  requires _sender != 0
  ensures it == 0 || it == 1

/// Waits until a value is taken or there is room: 0 when it was sent, 1 when no receiver is left (9.16 `send_no_receiver`). The value is copied by its type's routine `copy` (0 for a plain type).
pub fn runtime_channel_send(_sender: s64, _value: s64, _copy: s64) -> s64 {
  strata_channel_send(_sender, _value, _copy)
}

extern c fn strata_channel_receive(_receiver: s64) -> s64
  requires _receiver != 0
  ensures it == 0 || it == 1

/// Waits for a value: 1 when one was taken, which `runtime_channel_received` gives; 0 when every sender is closed and nothing is left (9.16 `recv_none`).
pub fn runtime_channel_receive(_receiver: s64) -> s64 {
  strata_channel_receive(_receiver)
}

extern c fn strata_channel_received() -> s64

/// The word of the value the running task just took, held by the caller.
pub fn runtime_channel_received() -> s64 {
  strata_channel_received()
}

extern c fn strata_sender_close(_sender: s64) -> s64
  requires _sender != 0
  ensures it == 0

/// Closes this holder's copy of a sender.
pub fn runtime_sender_close(_sender: s64) -> s64 {
  strata_sender_close(_sender)
}

extern c fn strata_select_begin() -> s64
  ensures it == 0

/// Starts a `select` in the running task: until `runtime_select_wait`, a send or a receive of the task adds an arm, numbered from 0, and is not carried out.
pub fn runtime_select_begin() -> s64 {
  strata_select_begin()
}

extern c fn strata_select_arm(_number: s64) -> s64
  requires _number >= 0
  ensures it == 0

/// Says the arm `number` was just added: a panic when the arm's operation was not one send, one receive or one deadline.
pub fn runtime_select_arm(_number: s64) -> s64 {
  strata_select_arm(_number)
}

extern c fn strata_select_deadline(_at: s64) -> s64
  ensures it == 0

/// Adds an arm that is ready at a time of the run's clock.
pub fn runtime_select_deadline(_at: s64) -> s64 {
  strata_select_deadline(_at)
}

extern c fn strata_select_wait() -> s64
  ensures it >= 0

/// Waits until an arm is ready and carries out that one's operation, no other's (9.16 `select_one`): the arm's number.
pub fn runtime_select_wait() -> s64 {
  strata_select_wait()
}

extern c fn strata_select_outcome() -> s64
  ensures it == 0 || it == 1

/// For the arm a `select` carried out: 0 when a value was taken or sent, 1 when the channel had ended or no receiver was left.
pub fn runtime_select_outcome() -> s64 {
  strata_select_outcome()
}

extern c fn strata_time_now() -> s64

/// The run's clock, in nanoseconds.
pub fn runtime_time_now() -> s64 {
  strata_time_now()
}

extern c fn strata_time_sleep(_until: s64) -> s64
  ensures it == 0

/// Waits until a time of the run's clock.
pub fn runtime_time_sleep(_until: s64) -> s64 {
  strata_time_sleep(_until)
}

extern c fn strata_time_virtual() -> s64
  ensures it == 0

/// Makes the run's clock virtual (9.7): it moves to the next deadline only when every task waits.
pub fn runtime_time_virtual() -> s64 {
  strata_time_virtual()
}

extern c fn strata_arena_begin() -> s64
  ensures it != 0

/// Opens an arena in the running task (10.3): what the task makes until its end goes to a heap of its own.
pub fn runtime_arena_begin() -> s64 {
  strata_arena_begin()
}

extern c fn strata_arena_copy(_arena: s64, _value: s64, _copy: s64) -> s64
  requires _arena != 0

/// A value copied to the heap around an arena, held by the caller: how a value leaves (10.8 `arenas_closed`).
pub fn runtime_arena_copy(_arena: s64, _value: s64, _copy: s64) -> s64 {
  strata_arena_copy(_arena, _value, _copy)
}

extern c fn strata_arena_end(_arena: s64) -> s64
  requires _arena != 0
  ensures it == 0

/// Frees an arena's heap. Nothing outside points into it.
pub fn runtime_arena_end(_arena: s64) -> s64 {
  strata_arena_end(_arena)
}

extern c fn strata_freeze(_value: s64, _copy: s64) -> s64
  ensures it != 0

/// Copies a value once into a frozen region, a block reached twice once (10.4): the region.
pub fn runtime_freeze(_value: s64, _copy: s64) -> s64 {
  strata_freeze(_value, _copy)
}

extern c fn strata_frozen_value(_region: s64) -> s64
  requires _region != 0

/// A frozen region's value: its blocks are never counted, and any task may read them.
pub fn runtime_frozen_value(_region: s64) -> s64 {
  strata_frozen_value(_region)
}

extern c fn strata_frozen_end(_region: s64) -> s64
  requires _region != 0
  ensures it == 0

/// Frees a frozen region.
pub fn runtime_frozen_end(_region: s64) -> s64 {
  strata_frozen_end(_region)
}

extern c fn strata_blocking_call(_function: s64, _arguments: s64, _count: s64) -> s64
  requires _function != 0 && _count >= 0 && _count <= 8

/// Calls a C function with the `count` words at `arguments` on a helper thread while the running task is parked (9.13, 9.16 `blocking_frees_carrier`): its result.
pub fn runtime_blocking_call(_function: s64, _arguments: s64, _count: s64) -> s64 {
  strata_blocking_call(_function, _arguments, _count)
}

extern c fn strata_descriptor_wait(_descriptor: s64, _writing: s64, _until: s64) -> s64
  requires _descriptor >= 0 && (_writing == 0 || _writing == 1)
  ensures it == 0 || it == 1

/// Waits until a descriptor can be read, or written, or until a time (-1: no time): 1 when it is ready, 0 when the time passed.
pub fn runtime_descriptor_wait(_descriptor: s64, _writing: s64, _until: s64) -> s64 {
  strata_descriptor_wait(_descriptor, _writing, _until)
}

/// The address of the routine that copies a value of a type for another task (SPEC.md 9.6), or 0 for a type whose values are plain words. The backend gives its code from the type of `value`.
pub fn copy_routine_of[T](_value: T) -> s64 { ?primitive }

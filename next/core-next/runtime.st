//! The C runtime's declarations (SPEC.md 11.1, 12.12): what every built-in of core is written over. Each C function is an `extern c` with its contracts, and the function `runtime_…` of the same name wraps it for core's other modules. Every one takes and gives words, as compiled code holds values.
//! A C function that never returns (`strata_panic`, `strata_fail`, `strata_exit`) ensures `it != it`, a result no value meets: nothing after its call is reached. An address or a length the runtime gives is below 2^48 (281474976710656), the part of a 64-bit address space a program's memory lies in.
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
pub fn hash_of[T](_value: T) -> s64
  ensures it >= 0 { ?primitive }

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
  ensures 0 < it && it < 281474976710656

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
  ensures 0 < it && it < 281474976710656

/// The address of a text's bytes.
pub fn runtime_text_address(_text: s64) -> s64 {
  strata_text_address(_text)
}

extern c pure fn strata_text_length(_text: s64) -> s64
  ensures 0 <= it && it < 281474976710656

pub fn runtime_text_length(_text: s64) -> s64 {
  strata_text_length(_text)
}

extern c fn strata_text_new(_length: s64) -> s64
  requires _length >= 0
  ensures 0 < it && it < 281474976710656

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

extern c fn strata_make_folder(_path: s64) -> s64

/// Makes a folder and the missing ones above it: 1, or 0.
pub fn runtime_make_folder(_path: s64) -> s64 {
  strata_make_folder(_path)
}

extern c fn strata_int_word(_value: s64) -> s64

/// The word of an `Int` that fits 64 bits; a panic for one that doesn't.
pub fn int_word(_value: Int) -> s64
  assumed ensures Int(it) == _value {
  strata_int_word(word_of(_value))
}

extern c fn strata_int_from_word(_value: s64, _signed: s64) -> s64

/// The `Int` of a signed word.
pub fn int_of(_word: s64) -> Int
  assumed ensures it == Int(_word) {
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

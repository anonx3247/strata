//! The C runtime's declarations (SPEC.md 12.12): what every built-in of core is written over.
//! Interim: this module stands for `core.runtime`. `extern c` is not built yet, so each C function is declared as a function named by its symbol with a `?primitive` body; every one takes and gives words. Its names are bare in core, as its module's name says it isn't the real one. It refers to `core.numbers` for the word type alone, and nothing it refers to refers back: so the integers' operations are not written over it but lowered by the backend, and `collections` and `text` fail by a code, not by `panic` with a text.

/// A value as the word compiled code holds it.
pub fn word_of[T](_value: T) -> s64 { ?primitive }

/// The value a word holds.
pub fn value_of[T](_word: s64) -> T { ?primitive }

/// The address of `words` zeroed words, never freed.
pub fn strata_allocate(_words: s64) -> s64 { ?primitive }

/// Stops the program with a message on standard error.
pub fn strata_panic(_message: s64) -> s64 { ?primitive }

/// Stops the program with the message of a code: 1 an index outside a list, 2 a byte offset outside a text, 3 a slice outside a text, 4 a key a dict does not have.
pub fn strata_fail(_code: s64) -> s64 { ?primitive }

/// Ends the program with an exit code.
pub fn strata_exit(_code: s64) -> s64 { ?primitive }

/// The word at `address` plus `offset` words.
pub fn strata_load(_address: s64, _offset: s64) -> s64 { ?primitive }

pub fn strata_store(_address: s64, _offset: s64, _value: s64) -> s64 { ?primitive }

/// The byte at `address` plus `offset` bytes.
pub fn strata_load_byte(_address: s64, _offset: s64) -> s64 { ?primitive }

pub fn strata_store_byte(_address: s64, _offset: s64, _value: s64) -> s64 { ?primitive }

pub fn strata_copy_bytes(_to: s64, _from: s64, _count: s64) -> s64 { ?primitive }

pub fn strata_copy_words(_to: s64, _from: s64, _count: s64) -> s64 { ?primitive }

/// Writes `length` bytes at `address` to a descriptor: the count written, or -1.
pub fn strata_write(_descriptor: s64, _address: s64, _length: s64) -> s64 { ?primitive }

pub fn strata_integer_add(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_sub(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_mul(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_div(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_rem(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_pow(_base: s64, _exponent: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_neg(_value: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_and(_left: s64, _right: s64) -> s64 { ?primitive }

pub fn strata_integer_or(_left: s64, _right: s64) -> s64 { ?primitive }

pub fn strata_integer_xor(_left: s64, _right: s64) -> s64 { ?primitive }

pub fn strata_integer_shl(_value: s64, _count: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_shr(_value: s64, _count: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_wrapping_add(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_wrapping_sub(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_wrapping_mul(_left: s64, _right: s64, _bits: s64, _signed: s64) -> s64 { ?primitive }

/// 1 when `left < right`, else 0.
pub fn strata_integer_less(_left: s64, _right: s64, _signed: s64) -> s64 { ?primitive }

pub fn strata_integer_less_or_equal(_left: s64, _right: s64, _signed: s64) -> s64 { ?primitive }

/// 1 when two words are the same, else 0.
pub fn strata_equal_words(_left: s64, _right: s64) -> s64 { ?primitive }

/// 1 when an integer of a type (signed or not) fits a type of `bits` bits, else 0.
pub fn strata_integer_fits(_value: s64, _from_signed: s64, _bits: s64, _to_signed: s64) -> s64 { ?primitive }

/// An integer's decimal text.
pub fn strata_integer_text(_value: s64, _signed: s64) -> s64 { ?primitive }

/// The address of a text's bytes.
pub fn strata_text_address(_text: s64) -> s64 { ?primitive }

pub fn strata_text_length(_text: s64) -> s64 { ?primitive }

/// A new text of `length` zero bytes, to fill before anything reads it.
pub fn strata_text_new(_length: s64) -> s64 { ?primitive }

pub fn strata_text_equal(_left: s64, _right: s64) -> s64 { ?primitive }

/// -1, 0 or 1: the order of two texts by their bytes.
pub fn strata_text_compare(_left: s64, _right: s64) -> s64 { ?primitive }

/// The offset of the first `part` in `text` at or after `from`, or -1.
pub fn strata_text_find(_text: s64, _part: s64, _from: s64) -> s64 { ?primitive }

pub fn strata_print_line(_text: s64) -> s64 { ?primitive }

/// The text of why the last file operation failed.
pub fn strata_last_error() -> s64 { ?primitive }

/// The text of a file, or 0.
pub fn strata_read_file(_path: s64) -> s64 { ?primitive }

/// 1, or 0 when the file can't be written.
pub fn strata_write_file(_path: s64, _text: s64) -> s64 { ?primitive }

pub fn strata_argument_count() -> s64 { ?primitive }

pub fn strata_argument(_index: s64) -> s64 { ?primitive }

pub fn strata_is_folder(_path: s64) -> s64 { ?primitive }

/// Reads a folder's entry names, sorted: how many, or -1.
pub fn strata_list_folder(_path: s64) -> s64 { ?primitive }

pub fn strata_folder_entry(_index: s64) -> s64 { ?primitive }

//! The types every program names: `Bool`, `Option`, `Result`, `Type`, `Never`.
//! Interim: a type the language can't express yet is declared `?primitive`.

/// The type of types.
pub type Type = ?primitive

/// The type with no value.
pub type Never = ?primitive

/// `true` and `false`.
pub type Bool =
  | True
  | False

/// A value that may be absent.
pub type Option[T] =
  | Some(T)
  | None

/// A success, or an error.
pub type Result[T, E] =
  | Ok(T)
  | Err(E)

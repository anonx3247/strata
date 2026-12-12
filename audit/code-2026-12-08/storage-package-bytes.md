# Audit: compiler-next/storage, package, bytes

Paths relative to /Users/neosapien/dev/strata-audit/next/compiler-next. Read-only review; nothing was run.

## 1. MEDIUM, CONFIRMED: a top-level folder named `compiler` (or `body-uses`) can never be cached
storage/store.strata:138 (cache_file), :272 (body_uses_file), :508 (writer_file)
- Defect: module caches live at `.strata/cache/<relative path>`. The cache also keeps two plain files in that same folder: `.strata/cache/compiler` (the compiler identity) and `.strata/cache/body-uses`. A package folder `compiler/` (or `body-uses/`) at the root needs the folder `.strata/cache/compiler/`, which collides with the identity file.
- Scenario: a package has `compiler/lex.strata`. `own_cache` writes the file `.strata/cache/compiler`. Then `write_cache` calls `make_folders_of(".strata/cache/compiler/lex.strata")`, `is_folder` is false, and `make_folder` fails because a file is already there. Every load returns an Err, so loading or checking this package fails until the folder is renamed. If the folder were made first, `own_cache` would fail instead.
- Fix: keep the bookkeeping files outside the mirrored tree (for example `.strata/compiler` and `.strata/body-uses`, or `.strata/cache/modules/...` for the module caches).

## 2. MEDIUM, CONFIRMED: `lock_package` can loop forever
storage/store.strata:662-683
- Defect: `waited` only goes up in the `else` branch. When the holder is dead but `disk.remove(file)` fails (the result is thrown away with `_ :=`), the loop runs again without waiting and without counting. The 10-minute limit never fires, and each pass starts two or three processes (ln, readlink, kill).
- Scenario: a crashed edit left `.strata/edit.lock`, and `.strata` is now read-only (or the user doesn't own it). `strata edit` spins at full CPU forever.
- Fix: count every pass (`waited += 1` outside the if), or return the error when the remove fails.

## 3. MEDIUM, PLAUSIBLE: a crash after an edit can leave the body-use list stale, so later results are stale too
command/edit_module.strata:101-125 (uses storage/store.strata write_texts / write_cache_with / write_body_uses)
- Defect: `edit_module` makes three separate atomic writes: the text (journal), the cache, then `body-uses`. Each one is atomic, but the three together are not.
- Scenario: an edit adds `unfold f` to module M. The text and M's cache are written, then the process is killed before `write_body_uses`. M's cache is fresh (its digest matches), so `load_current` takes the fast path, and `read_body_uses` returns the old list (it is not None, so it is not rebuilt). A later `edit_module` that changes f's body sees no user of that body in `users_stand`, keeps M's stored check, and that check is now stale.
- Fix: write `body-uses` before the cache, or remove it first so it is rebuilt from the caches. Or list it in the same journal.

## 4. LOW, PLAUSIBLE: dotted encoding in `body-uses` loses module names that contain `.`
storage/store.strata:323-338 (dotted_parts / dotted_path), :58 read_folder
- Defect: `read_folder` takes any file stem as a module name, including `a.b.strata`, which becomes the path ["a.b"]. In `body-uses` that path is written as `a.b` and read back as ["a","b"]. A name with a space breaks the 5-field split, but that case is safe: the list becomes None and is rebuilt.
- Scenario: `a.b.strata` unfolds `f` in another module. The body use is read back under the wrong module, so `users_stand` can miss it. Not a bug if module names are checked to be identifiers somewhere else (I did not find that check in this area).
- Fix: reject stems that are not identifiers in `read_folder`, or escape the names in the file.

## 5. LOW, PLAUSIBLE: race when a stale lock is broken
storage/store.strata:673-677
- Defect: there is a gap between the second `holder_of(file) == holder` check and `disk.remove(file)`. Another waiter can remove the dead lock and take its own lock in that gap, and this waiter then removes the live lock. A reused PID makes the same failure look like a live lock.
- Scenario: two `edit`s are waiting on a crashed holder. Both run, and the package files can be lost or mixed.
- Fix: rename the stale link to a unique name, then check what that link points to before deleting it. Or use `flock`/O_EXCL plus a check on the PID's start time.

## 6. LOW, CONFIRMED: `stamps_hold` skips a dependency it cannot resolve
package/loading.strata:460-479
- Defect: when a dependency key is no longer found (`None`), it is left out of `relied` instead of making the stamp fail. The stamp still changes in almost every case. But a missing key is a sure sign the stamp is stale, and the check rests on the hash being different.
- Fix: `None => return false`.

## 7. LOW, CONFIRMED: `task_stack` misreads decimals
storage/files.strata:144-170
- Scenario: `task_stack = "1.5 MiB"`: the `.` is skipped, so the digits read as 15 and the result is 15 MiB, not 1.5 MiB. Any letter K/M/G anywhere sets the unit, and `"8 MiB 2"` ignores the 2.
- Fix: accept only `digits [space] [KiB|MiB|GiB]` and report anything else.

## 8. LOW, CONFIRMED: modules below depth 16 are dropped without a word
storage/store.strata:49, :76
- Scenario: a module 17 folders deep is never loaded. Imports of it fail with "not found" instead of a clear error.
- Fix: report a folder that is too deep.

## 9. LOW, CONFIRMED: the strata.toml reader is fragile
storage/files.strata:17-37, :72-95
- A trailing comment (`name = "x" # app`) gives None. A dependency path that contains `=` is refused. These cases fail loudly (no silent wrong value), but they are valid TOML.

## Missing round-trip laws
- `write_bytes`/`write_text` have round-trip laws, but they are stated over `length_prefixed`, which returns `[]` when the length doesn't fit u64. No law links `write_bytes(out, c)` to `out + length_prefixed(c)` (only `write_all_appends` exists).
- `write_body_uses`/`read_body_uses` have no round-trip law (finding 4 is exactly what such a law would catch).
- `package_dependencies` has no law that `Dependency` written as text reads back the same. There are tests only.
- `write_cache_with`/`read_module_file`: no law that reading back gives the stored module, the hashes, and `fresh == true` for the same text. (`accepted_is_written` covers decoding only.)
- `bytes_round_trip`, `text_round_trip` and `write_all_appends` are stated with `?proof_…` holes, which is allowed at L3+.

## Breaches of the repo rules
- Comments that state facts about the code instead of a contract:
  - storage/store.strata:459 `// the journal is whole or absent: …`
  - storage/store.strata:679 `// gone: its lock is removed, …`. It is also in the wrong branch: it sits above the sleep, not above the remove at :676.
  - package/current.strata:274 `// the tree its old cache holds is of another text`
  - package/planning.strata:559-560, :714-715
- package/planning.strata:482 `plan_with` has no doc comment.
- Abbreviation-like name: `value_2`/`value_3` in storage/decode.strata (parse_file) are throwaway names. Minor.

## Checked and found sound
- bytes: LEB128 reads (shortest form, 64-bit bound), fixed-width reads, length checked before the copy in read_bytes/read_text, UTF-8 checks (overlong, surrogates, above U+10FFFF).
- sha256 padding size.
- decode preamble offsets checked against the file length. The count loops stop at the end of the file.
- The journal protocol, and the cache digest taken over the text actually read.

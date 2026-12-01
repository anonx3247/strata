//! Reads a module file (SPEC.md sections 4.2 to 4.5 and 4.10): total on
//! any bytes, every malformed file an error.

use tree.{
  Definition,
  Function,
  Extern,
  TypeDefinition,
  Trait,
  Impl,
  Test,
  Conflict,
  Constant,
  Law,
  Expression,
  ExpressionForm,
  Integer,
  Decimal,
  Text,
  Local,
  Global,
  SelfType,
  Call,
  Lambda,
  Construct,
  RecordLiteral,
  Tuple,
  ListLiteral,
  FieldAccess,
  TupleElement,
  Block,
  If,
  Match,
  Return,
  Break,
  Continue,
  And,
  Or,
  Implies,
  Iff,
  Not,
  Is,
  Scope,
  Spawn,
  Await,
  Select,
  Race,
  Arena,
  Frozen,
  It,
  Move,
  SelfValue,
  Mock,
  Old,
  Comptime,
  RecordType,
  TupleType,
  Named,
  Atom,
  SumType,
  FunctionType,
  Refinement,
  TypeApplication,
  Hole,
  Statement,
  Bind,
  Assign,
  While,
  For,
  Assert,
  Debug,
  Evaluate,
  Simplify,
  Fact,
  Unfold,
  Witness,
  Assume,
  Lemma,
  Calc,
  Decide,
  Pattern,
  PatternForm,
  Wildcard,
  Binding,
  LiteralPattern,
  NamedPattern,
  RecordPattern,
  ListPattern,
  TuplePattern,
  TypeTest,
  Alternatives,
  Contract,
  Requires,
  Ensures,
  Decreases,
  Target,
  Static,
  Bound,
  Dynamic,
  Value,
  Parameter,
  TypeParameter,
  Field,
  Arm,
  SelectArm,
  RaceArm,
  Key,
  Id,
  ModulePath,
  LiteralNumber,
  Small,
  Large,
  ParameterMode,
  Plain,
  Mutable,
  Capability,
  AtComptime,
  Variance,
  Covariant,
  Contravariant,
  Invariant,
  ForeignLanguage,
  C,
  Rust,
  Python,
  TypeScript,
  MockBehaviour,
  DoesNothing,
  Ghost,
  Generated,
  Procedure,
  Arithmetic,
  Nonlinear,
  Bits,
  Compute,
  Auto,
  Module,
  Import,
  WholeModule,
  Names,
  ImportedName,
  ImportedDefinition,
  ImportedModule,
  NodeKey,
  NodeIndex,
  Argument,
  FieldValue,
  FieldPattern,
  CalcStep,
  ModelDeclaration,
  ModelValue,
  LawProof,
}
use bytes.{
  Byte,
  DecodeError,
  read_unsigned,
  read_signed,
  read_bool,
  read_id,
  read_fixed,
  read_bytes,
  read_text,
  as_buffer,
}
use walk.{
  Node,
  DefinitionNode,
  ExpressionNode,
  PatternNode,
  StatementNode,
  ParameterNode,
  TypeParameterNode,
  FieldNode,
  ArmNode,
  SelectArmNode,
  RaceArmNode,
  ContractNode,
}
use node_writer.{PoolConstant, TextConstant, NumberConstant, is_large}
use file_layout.{
  Hash,
  Check,
  ReferenceName,
  StoredModule,
  EntryHashes,
  Dependency,
}
use encode.{encode_buffer, preamble_length}

/// What reading a file keeps: the bytes and the offset reached, the pool,
/// the id table as keys, the types read so far and the stack of nodes.
type Reader = {
  bytes: List[Int],
  at: Int,
  constants: List[PoolConstant],
  keys: List[Key],
  type_: Int,
  shared: List[Expression],
  shared_total: Int,
  local: List[Expression],
  stack: List[Node],
}

/// A header and where the pool ends, with the pool itself.
type Contents = { header: Header, constants: List[PoolConstant], texts_at: Int }

/// The table of contents of a module file (section 4.3), as the file holds
/// it: names read from the pool, every other index as written.
pub type Header = {
  pub interfaces_start: Int,
  pub bodies_start: Int,
  pub constants_start: Int,
  pub texts_start: Int,
  pub doc: List[String],
  pub imports: List[HeaderImport],
  pub modules: List[ModulePath],
  pub type_: List[Declared],
  pub refs: List[Ref],
  pub entries: List[Entry],
}

/// An import of the header: `module` is an index into `modules`. A whole
/// module's has no `names`, and its `alias` is the module's.
pub type HeaderImport = {
  pub whole: Bool,
  pub module: Int,
  pub alias: Option[String],
  pub names: List[HeaderName],
}

/// An imported name: a definition, `key` an index into the id table, or a module below the import's.
pub type HeaderName =
  | HeaderDefinition { pub key: Int, pub alias: Option[String] }
  | HeaderModule { pub name: String, pub alias: Option[String] }

/// An id of the module, its name, and the index of the definition that
/// declares it.
pub type Declared = { pub id: Id, pub name: Option[String], pub owner: Int }

/// A key of another module: `module` is an index into `modules`.
pub type Ref = { pub module: Int, pub id: Id, pub name: String }

/// A dependency of an entry: `key` is an index into the id table.
pub type EntryDependency = { pub key: Int, pub on_body: Bool }

/// A definition's entry: `definition` and each dependency are indices into
/// the id table.
pub type Entry = {
  pub definition: Int,
  pub public: Bool,
  pub variant: Int,
  pub interface_hash: Hash,
  pub code_hash: Hash,
  pub dependencies: List[EntryDependency],
  pub stamp: Hash,
  pub interface_size: Int,
  pub body_size: Int,
  pub text_size: Int,
}

/// A file's module and the hashes its entries hold.
type Parsed = { stored: StoredModule, hashes: List[EntryHashes] }

/// A definition's bodies and how many were taken.
type BodySource = { bodies: List[Expression], next: Int }

/// A file's table of contents alone (section 4.3): the header, with names
/// read from the pool, and no definition decoded. Refuses what the header's
/// own bytes show to be malformed; `decode_file` checks the whole file.
pub fn read_header(_bytes: List[Byte]) -> Result[Header, DecodeError] {
  contents := read_contents(as_buffer(_bytes))!
  contents.header
}

/// Reads the pool and the header of a file.
fn read_contents(_bytes: List[Int]) -> Result[Contents, DecodeError] {
  offsets := read_preamble(_bytes)!
  mut reader := Reader {
    bytes: _bytes,
    at: offsets.constants_start,
    constants: [],
    keys: [],
    type_: 0,
    shared: [],
    shared_total: 0,
    local: [],
    stack: [],
  }
  _ := read_pool(mut reader)!
  texts_at := reader.at
  mut reader.at = preamble_length()
  header := read_header_fields(mut reader, offsets)!
  if reader.at != header.interfaces_start {
    return refused(
      reader,
      message: "the header does not end where the interfaces start",
    )
  }
  Contents { header, constants: reader.constants, texts_at }
}

/// Reads the file's start: the magic, version 2, kind 0 and the four
/// offsets, each within the file and none before the one before it.
fn read_preamble(_bytes: List[Int]) -> Result[Header, DecodeError] {
  magic := [83, 84, 82, 65, 84, 65]
  mut index := 0
  while index < 6
    invariant index >= 0 {
    if index >= _bytes.len() || _bytes[index] != magic[index] {
      return DecodeError {
        position: index,
        message: "the file does not start with STRATA",
      }
    }
    index += 1
  }
  version := read_unsigned(bytes: _bytes, at: 6)!
  if version.value != 2 {
    return DecodeError {
      position: 6,
      message: "the file's format version is not 2",
    }
  }
  kind := read_unsigned(bytes: _bytes, at: version.next)!
  if kind.value != 0 {
    return DecodeError {
      position: version.next,
      message: "the file is not a module file",
    }
  }
  interfaces := read_fixed(bytes: _bytes, at: kind.next, width: 8)!
  of_bodies := read_fixed(bytes: _bytes, at: interfaces.next, width: 8)!
  constants := read_fixed(bytes: _bytes, at: of_bodies.next, width: 8)!
  texts := read_fixed(bytes: _bytes, at: constants.next, width: 8)!
  if interfaces.value < texts.next
    || of_bodies.value < interfaces.value
    || constants.value < of_bodies.value
    || texts.value < constants.value
    || texts.value > _bytes.len() {
    return DecodeError {
      position: kind.next,
      message: "an offset is out of the file or of its order",
    }
  }
  Header {
    interfaces_start: interfaces.value,
    bodies_start: of_bodies.value,
    constants_start: constants.value,
    texts_start: texts.value,
    doc: [],
    imports: [],
    modules: [],
    type_: [],
    refs: [],
    entries: [],
  }
}

/// Reads the pool at the reader's offset: the count, each constant's
/// offset, then each constant where its offset says.
fn read_pool(mut _reader: Reader) -> Result[Bool, DecodeError] {
  count := take(mut _reader)!
  mut offsets: List[Int] = []
  mut index := 0
  while index < count {
    read := read_fixed(bytes: _reader.bytes, at: _reader.at, width: 4)!
    mut _reader.at = read.next
    mut offsets.push(read.value)
    index += 1
  }
  for offset in offsets {
    if offset != _reader.at {
      return refused(
        reader: _reader,
        message: "a constant is not where its offset says",
      )
    }
    tag := take(mut _reader)!
    if tag == 0 {
      read := read_text(bytes: _reader.bytes, at: _reader.at)!
      mut _reader.at = read.next
      mut _reader.constants.push(TextConstant(read.value))
    } else if tag == 1 {
      read := read_bytes(bytes: _reader.bytes, at: _reader.at)!
      if !is_large(read.value) {
        return refused(
          reader: _reader,
          message: "a large number is below 2^64 or ends with a zero byte",
        )
      }
      mut _reader.at = read.next
      mut _reader.constants.push(NumberConstant(read.value))
    } else {
      return refused(
        reader: _reader,
        message: "a constant is neither a text nor a number",
      )
    }
  }
  true
}

/// Reads a `uint`.
fn take(mut _reader: Reader) -> Result[Int, DecodeError] {
  read := read_unsigned(bytes: _reader.bytes, at: _reader.at)!
  mut _reader.at = read.next
  read.value
}

/// An error at the reader's offset.
fn refused(reader: Reader, message: String) -> DecodeError {
  DecodeError { position: reader.at, message }
}

/// Reads the header at the reader's offset into `header`, which holds the
/// offsets.
fn read_header_fields(
  mut reader: Reader,
  offsets: Header,
) -> Result[Header, DecodeError] {
  doc := take_texts(mut reader)!
  import_count := take(mut reader)!
  mut imports: List[HeaderImport] = []
  mut index := 0
  while index < import_count {
    tag := take(mut reader)!
    module := take(mut reader)!
    if tag == 0 {
      alias := take_optional_text(mut reader)!
      mut imports.push(HeaderImport { whole: true, module, alias, names: [] })
    } else if tag == 1 {
      name_count := take(mut reader)!
      mut names: List[HeaderName] = []
      mut place := 0
      while place < name_count {
        kind := take(mut reader)!
        if kind == 0 {
          key := take(mut reader)!
          alias := take_optional_text(mut reader)!
          mut names.push(HeaderDefinition { key, alias })
        } else if kind == 1 {
          below := take_text(mut reader)!
          alias := take_optional_text(mut reader)!
          mut names.push(HeaderModule { name: below, alias })
        } else {
          return refused(
            reader,
            message: "an imported name is neither a definition nor a module",
          )
        }
        place += 1
      }
      mut imports.push(
        HeaderImport { whole: false, module, alias: None, names },
      )
    } else {
      return refused(
        reader,
        message: "an import is neither a module's nor of names",
      )
    }
    index += 1
  }
  module_count := take(mut reader)!
  mut modules: List[ModulePath] = []
  index = 0
  while index < module_count {
    package := take_text(mut reader)!
    path := take_texts(mut reader)!
    mut modules.push(ModulePath { package, path })
    index += 1
  }
  declared_count := take(mut reader)!
  mut declared: List[Declared] = []
  index = 0
  while index < declared_count {
    id := take_id(mut reader)!
    name := take_optional_text(mut reader)!
    owner := take(mut reader)!
    mut declared.push(Declared { id, name, owner })
    index += 1
  }
  ref_count := take(mut reader)!
  mut refs: List[Ref] = []
  index = 0
  while index < ref_count {
    module := take(mut reader)!
    id := take_id(mut reader)!
    name := take_text(mut reader)!
    mut refs.push(Ref { module, id, name })
    index += 1
  }
  entry_count := take(mut reader)!
  mut entries: List[Entry] = []
  index = 0
  while index < entry_count {
    definition := take(mut reader)!
    public := take_bool(mut reader)!
    variant := take(mut reader)!
    interface_hash := take_hash(mut reader)!
    code_hash := take_hash(mut reader)!
    dependency_count := take(mut reader)!
    mut dependencies: List[EntryDependency] = []
    mut place := 0
    while place < dependency_count {
      key := take(mut reader)!
      on_body := take_bool(mut reader)!
      mut dependencies.push(EntryDependency { key, on_body })
      place += 1
    }
    stamp := take_hash(mut reader)!
    interface_size := take(mut reader)!
    body_size := take(mut reader)!
    text_size := take(mut reader)!
    mut entries.push(
      Entry {
        definition,
        public,
        variant,
        interface_hash,
        code_hash,
        dependencies,
        stamp,
        interface_size,
        body_size,
        text_size,
      },
    )
    index += 1
  }
  Header { ...offsets, doc, imports, modules, type_: declared, refs, entries }
}

/// Reads a list of texts.
fn take_texts(mut _reader: Reader) -> Result[List[String], DecodeError] {
  count := take(mut _reader)!
  mut texts: List[String] = []
  mut index := 0
  while index < count {
    mut texts.push(take_text(mut _reader)!)
    index += 1
  }
  texts
}

/// Reads a constant's index and gives its text.
fn take_text(mut _reader: Reader) -> Result[String, DecodeError] {
  index := take(mut _reader)!
  match _reader.constants.get(index) {
    Some(TextConstant(text)) => text,
    Some(NumberConstant(_)) => refused(
      reader: _reader,
      message: "a text names a constant that is a number",
    ),
    None => refused(
      reader: _reader,
      message: "a constant's index is past the pool",
    ),
  }
}

/// Reads an `option` of a text.
fn take_optional_text(
  mut _reader: Reader,
) -> Result[Option[String], DecodeError] {
  if take_bool(mut _reader)! {
    text := take_text(mut _reader)!
    Ok(Some(text))
  } else {
    Ok(None)
  }
}

/// Reads a `bool`.
fn take_bool(mut _reader: Reader) -> Result[Bool, DecodeError] {
  read := read_bool(bytes: _reader.bytes, at: _reader.at)!
  mut _reader.at = read.next
  read.value
}

/// Reads an `id`.
fn take_id(mut _reader: Reader) -> Result[Id, DecodeError] {
  read := read_id(bytes: _reader.bytes, at: _reader.at)!
  mut _reader.at = read.next
  read.value
}

/// Reads a `hash`: 16 bytes.
fn take_hash(mut _reader: Reader) -> Result[Hash, DecodeError] {
  mut hash: List[Byte] = []
  mut index := 0
  while index < 16
    invariant index >= 0 && index <= 16 && hash.len() == index {
    place := _reader.at + index
    if place < 0 || place >= _reader.bytes.len() {
      return refused(
        reader: _reader,
        message: "a hash runs past the end of the file",
      )
    }
    byte := _reader.bytes[place]
    if byte < 0 || byte > 255 {
      return refused(reader: _reader, message: "a value is not a byte")
    }
    mut hash.push(byte)
    index += 1
  }
  mut _reader.at += 16
  hash
}

/// What "canonical" means (section 4.11, `encode_decode`): a file the
/// decoder accepts is, byte for byte, the file the encoder writes for its
/// module with the hashes the file's entries hold.
pub law accepted_is_written(bytes: List[Byte], path: ModulePath)
  holds match decode_file(bytes, path) {
    Ok(stored) => encode_buffer(stored, hashes: stored_hashes(bytes, path))
      == Ok(as_buffer(bytes)),
    Err(_) => true,
  }
  by ?proof_of_accepted_is_written

/// The module a file at `path` holds, with the names of the other modules'
/// keys it uses and each definition's check. Total: every byte string gives
/// a module or an error. A file is accepted only when it is, byte for byte,
/// what `encode_buffer` writes for its module with the hashes its entries
/// hold; the hashes themselves are not checked (section 4.10).
pub fn decode_file(
  bytes: List[Byte],
  path: ModulePath,
) -> Result[StoredModule, DecodeError] {
  buffer := as_buffer(bytes)
  match parse_file(bytes: buffer, path) {
    Err(problem) => problem,
    Ok(parsed) => {
      written := encode_buffer(stored: parsed.stored, hashes: parsed.hashes)
      if written == Ok(buffer) {
        parsed.stored
      } else {
        match written {
          Err(problem) => DecodeError { position: 0, message: problem.message },
          Ok(other) => DecodeError {
            position: first_difference(left: other, right: buffer),
            message: "the file is not in its one form",
          },
        }
      }
    },
  }
}

/// Reads a whole file as the module it holds and the hashes of its entries,
/// refusing what can't be read; `decode_file` then refuses what the encoder
/// would not have written.
fn parse_file(
  bytes: List[Int],
  path: ModulePath,
) -> Result[Parsed, DecodeError] {
  contents := read_contents(bytes)!
  header := contents.header
  start := preamble_length()
  mut keys: List[Key] = []
  mut names: Dict[Id, String] = Dict {}
  for declared in header.type_ {
    mut keys.push(Key { module: path, id: declared.id })
    match declared.name {
      Some(name) => mut names.insert(key: declared.id, value: name),
      None => (),
    }
  }
  mut references: List[ReferenceName] = []
  for other in header.refs {
    key := Key {
      module: module_at(
        modules: header.modules,
        index: other.module,
        position: start,
      )!,
      id: other.id,
    }
    mut keys.push(key)
    mut references.push(ReferenceName { key, name: other.name })
  }
  mut imports: List[Import] = []
  for imported in header.imports {
    module := module_at(
      modules: header.modules,
      index: imported.module,
      position: start,
    )!
    if imported.whole {
      mut imports.push(WholeModule { module, alias: imported.alias })
    } else {
      mut imported_names: List[ImportedName] = []
      for name in imported.names {
        match name {
          HeaderDefinition { key: at, alias } => mut imported_names.push(
            ImportedDefinition {
              key: key_at(keys, index: at, position: start)!,
              alias,
            },
          ),
          HeaderModule { name: below, alias } => mut imported_names.push(
            ImportedModule { name: below, alias },
          ),
        }
      }
      mut imports.push(Names { module, names: imported_names })
    }
  }
  mut checks: List[Check] = []
  mut hashes: List[EntryHashes] = []
  for entry in header.entries {
    mut dependencies: List[Dependency] = []
    for relied in entry.dependencies {
      mut dependencies.push(
        Dependency {
          key: key_at(keys, index: relied.key, position: start)!,
          on_body: relied.on_body,
        },
      )
    }
    mut checks.push(Check { dependencies, stamp: entry.stamp })
    mut hashes.push(
      EntryHashes {
        interface_hash: entry.interface_hash,
        code_hash: entry.code_hash,
      },
    )
  }
  bodies_shared := read_unsigned(bytes, at: header.bodies_start)!
  mut reader := Reader {
    bytes,
    at: header.interfaces_start,
    constants: contents.constants,
    keys,
    type_: header.type_.len(),
    shared: [],
    shared_total: 0,
    local: [],
    stack: [],
  }
  interfaces_shared := take(mut reader)!
  mut reader.shared_total = interfaces_shared + bodies_shared.value
  mut index := 0
  while index < interfaces_shared {
    value_2 := read_expression_nodes(mut reader)!
    mut reader.shared.push(value_2)
    index += 1
  }
  if take(mut reader)! != header.entries.len() {
    return refused(reader, message: "the interfaces are not one per entry")
  }
  mut interfaces: List[Definition] = []
  mut own_types: List[List[Expression]] = []
  for entry in header.entries {
    began := reader.at
    mut reader.local = []
    local_count := take(mut reader)!
    index = 0
    while index < local_count {
      value_3 := read_expression_nodes(mut reader)!
      mut reader.local.push(value_3)
      index += 1
    }
    root := read_nodes(mut reader)!
    match root {
      DefinitionNode(definition) => mut interfaces.push(definition),
      _ => return refused(
        reader,
        message: "an interface's root is not a definition",
      ),
    }
    mut own_types.push(reader.local)
    if reader.at - began != entry.interface_size {
      return refused(
        reader,
        message: "an interface is not of the size its entry says",
      )
    }
  }
  if reader.at != header.bodies_start {
    return refused(
      reader,
      message: "the interfaces do not end where the bodies start",
    )
  }
  mut reader.local = []
  _ := take(mut reader)!
  index = 0
  while index < bodies_shared.value {
    value_4 := read_expression_nodes(mut reader)!
    mut reader.shared.push(value_4)
    index += 1
  }
  if take(mut reader)! != header.entries.len() {
    return refused(reader, message: "the bodies are not one part per entry")
  }
  mut definitions: List[Definition] = []
  mut place := 0
  for entry in header.entries {
    began := reader.at
    mut reader.local = if place < own_types.len() {
      own_types[place]
    } else {
      []
    }
    local_count := take(mut reader)!
    index = 0
    while index < local_count {
      value_5 := read_expression_nodes(mut reader)!
      mut reader.local.push(value_5)
      index += 1
    }
    body_count := take(mut reader)!
    mut source := BodySource { bodies: [], next: 0 }
    index = 0
    while index < body_count {
      mut source.bodies.push(read_expression_nodes(mut reader)!)
      index += 1
    }
    if place < interfaces.len() {
      mut definitions.push(
        with_bodies(definition: interfaces[place], mut source),
      )
    }
    if source.next != source.bodies.len() {
      return refused(
        reader,
        message: "a definition's bodies are not one per body its interface has",
      )
    }
    if reader.at - began != entry.body_size {
      return refused(
        reader,
        message: "a definition's bodies are not of the size its entry says",
      )
    }
    place += 1
  }
  if reader.at != header.constants_start {
    return refused(
      reader,
      message: "the bodies do not end where the constants start",
    )
  }
  mut reader.at = contents.texts_at
  if take(mut reader)! != header.entries.len() {
    return refused(reader, message: "the texts are not one part per entry")
  }
  mut local_names: Dict[NodeKey, String] = Dict {}
  mut docs: Dict[NodeKey, List[String]] = Dict {}
  mut comments: Dict[NodeKey, List[String]] = Dict {}
  place = 0
  for entry in header.entries {
    began := reader.at
    if place >= definitions.len() {
      return refused(reader, message: "the texts are not one part per entry")
    }
    owner := definitions[place].id
    name_count := take(mut reader)!
    index = 0
    while index < name_count {
      node := take_node_index(mut reader)!
      name := take_text(mut reader)!
      mut local_names.insert(
        key: NodeKey { definition: owner, node },
        value: name,
      )
      index += 1
    }
    doc_count := take(mut reader)!
    index = 0
    while index < doc_count {
      node := take_node_index(mut reader)!
      lines := take_texts(mut reader)!
      mut docs.insert(key: NodeKey { definition: owner, node }, value: lines)
      index += 1
    }
    comment_count := take(mut reader)!
    index = 0
    while index < comment_count {
      node := take_node_index(mut reader)!
      lines := take_texts(mut reader)!
      mut comments.insert(
        key: NodeKey { definition: owner, node },
        value: lines,
      )
      index += 1
    }
    if reader.at - began != entry.text_size {
      return refused(
        reader,
        message: "a definition's texts are not of the size its entry says",
      )
    }
    place += 1
  }
  if reader.at != bytes.len() {
    return refused(reader, message: "the file does not end after the constants")
  }
  module := Module {
    doc: header.doc,
    imports,
    definitions,
    names,
    local_names,
    docs,
    comments,
  }
  Parsed { stored: StoredModule { path, module, references, checks }, hashes }
}

/// The module path at an index of `modules`.
fn module_at(
  modules: List[ModulePath],
  index, position: Int,
) -> Result[ModulePath, DecodeError] {
  match modules.get(index) {
    Some(path) => path,
    None => DecodeError {
      position,
      message: "a module's index is past the modules",
    },
  }
}

/// The key at an index of the id table.
fn key_at(keys: List[Key], index, position: Int) -> Result[Key, DecodeError] {
  match keys.get(index) {
    Some(key) => key,
    None => DecodeError {
      position,
      message: "a key's index is past the id table",
    },
  }
}

/// Reads a list of nodes whose root is an expression: a type entry or a body.
fn read_expression_nodes(
  mut _reader: Reader,
) -> Result[Expression, DecodeError] {
  root := read_nodes(mut _reader)!
  match root {
    ExpressionNode(expression) => expression,
    _ => refused(
      reader: _reader,
      message: "a part's root is not an expression",
    ),
  }
}

/// Reads `count` nodes onto an empty stack and gives the one node left.
fn read_nodes(mut _reader: Reader) -> Result[Node, DecodeError] {
  count := take(mut _reader)!
  mut _reader.stack = []
  mut index := 0
  while index < count {
    _ := read_node(mut _reader)!
    index += 1
  }
  if _reader.stack.len() != 1 {
    return refused(
      reader: _reader,
      message: "a part's nodes leave more or less than its root",
    )
  }
  root := _reader.stack[0]
  mut _reader.stack = []
  root
}

/// Reads one node and puts it on the stack, its children taken off it.
fn read_node(mut _reader: Reader) -> Result[Bool, DecodeError] {
  tag := take(mut _reader)!
  if tag <= 8 {
    definition := read_definition(reader: mut _reader, tag)!
    mut _reader.stack.push(DefinitionNode(definition))
  } else if tag >= 16 && tag <= 63 {
    flags := if tag == 25 || tag == 32 || tag == 43 {
      take_flags(reader: mut _reader, bits_: 1)!
    } else if tag == 53 {
      take_flags(reader: mut _reader, bits_: 3)!
    } else {
      0
    }
    typed := take_typed(mut _reader)!
    form := read_expression(reader: mut _reader, tag, flags)!
    mut _reader.stack.push(ExpressionNode(Expression { type_: typed, form }))
  } else if tag >= 64 && tag <= 78 {
    statement := read_statement(reader: mut _reader, tag)!
    mut _reader.stack.push(StatementNode(statement))
  } else if tag >= 80 && tag <= 88 {
    flags := if tag == 81 || tag == 84 || tag == 86 || tag == 88 {
      take_flags(reader: mut _reader, bits_: 1)!
    } else {
      0
    }
    typed := take_typed(mut _reader)!
    form := read_pattern(reader: mut _reader, tag, flags)!
    mut _reader.stack.push(PatternNode(Pattern { type_: typed, form }))
  } else if tag >= 96 && tag <= 104 {
    node := read_part(reader: mut _reader, tag)!
    mut _reader.stack.push(node)
  } else {
    return refused(reader: _reader, message: "a node has an unknown tag")
  }
  true
}

/// Reads a definition's fields; each body's place holds `body_to_come`.
fn read_definition(
  mut reader: Reader,
  tag: Int,
) -> Result[Definition, DecodeError] {
  if tag == 0 {
    flags := take_flags(mut reader, bits_: 2)!
    id := take_declared(mut reader)!
    type_parameter_count := take(mut reader)!
    parameter_count := take(mut reader)!
    contract_count := take(mut reader)!
    contracts := pop_contracts(mut reader, count: contract_count)!
    result := pop_expression(mut reader)!
    parameters := pop_parameters(mut reader, count: parameter_count)!
    type_parameters := pop_type_parameters(
      mut reader,
      count: type_parameter_count,
    )!
    return Definition {
      id,
      public: flag(flags, index: 0),
      form: Function {
        type_parameters,
        parameters,
        result,
        contracts,
        body: body_place(flag(flags, index: 1)),
      },
    }
  }
  if tag == 1 {
    flags := take_flags(mut reader, bits_: 3)!
    id := take_declared(mut reader)!
    language := take_language(mut reader)!
    parameter_count := take(mut reader)!
    contract_count := take(mut reader)!
    contracts := pop_contracts(mut reader, count: contract_count)!
    result := pop_expression(mut reader)!
    parameters := pop_parameters(mut reader, count: parameter_count)!
    return Definition {
      id,
      public: flag(flags, index: 0),
      form: Extern {
        language,
        blocking_: flag(flags, index: 1),
        pure_: flag(flags, index: 2),
        parameters,
        result,
        contracts,
      },
    }
  }
  if tag == 2 {
    flags := take_flags(mut reader, bits_: 2)!
    id := take_declared(mut reader)!
    type_parameter_count := take(mut reader)!
    value := pop_expression(mut reader)!
    type_parameters := pop_type_parameters(
      mut reader,
      count: type_parameter_count,
    )!
    return Definition {
      id,
      public: flag(flags, index: 0),
      form: TypeDefinition {
        distinct_: flag(flags, index: 1),
        type_parameters,
        value,
      },
    }
  }
  if tag == 3 {
    flags := take_flags(mut reader, bits_: 1)!
    id := take_declared(mut reader)!
    type_parameter_count := take(mut reader)!
    supertrait_count := take(mut reader)!
    model_count := take(mut reader)!
    mut model_ids: List[Id] = []
    mut index := 0
    while index < model_count {
      mut model_ids.push(take_declared(mut reader)!)
      index += 1
    }
    contract_count := take(mut reader)!
    law_count := take(mut reader)!
    method_count := take(mut reader)!
    methods := pop_definitions(mut reader, count: method_count)!
    laws := pop_definitions(mut reader, count: law_count)!
    contracts := pop_contracts(mut reader, count: contract_count)!
    model_types := pop_expressions(mut reader, count: model_ids.len())!
    supertraits := pop_expressions(mut reader, count: supertrait_count)!
    type_parameters := pop_type_parameters(
      mut reader,
      count: type_parameter_count,
    )!
    mut models: List[ModelDeclaration] = []
    index = 0
    while index < model_ids.len() && index < model_types.len()
      invariant index >= 0 {
      mut models.push(
        ModelDeclaration { id: model_ids[index], type_: model_types[index] },
      )
      index += 1
    }
    return Definition {
      id,
      public: flag(flags, index: 0),
      form: Trait {
        type_parameters,
        supertraits,
        models,
        contracts,
        laws,
        methods,
      },
    }
  }
  if tag == 4 {
    flags := take_flags(mut reader, bits_: 2)!
    id := take_declared(mut reader)!
    type_parameter_count := take(mut reader)!
    model_keys := take_keys(mut reader)!
    law_count := take(mut reader)!
    mut laws: List[LawProof] = []
    mut index := 0
    while index < law_count {
      proven := take_key(mut reader)!
      present := take_bool(mut reader)!
      mut laws.push(LawProof { law_: proven, proof: body_place(present) })
      index += 1
    }
    derived := take_optional_key(mut reader)!
    method_count := take(mut reader)!
    methods := pop_definitions(mut reader, count: method_count)!
    model_values := pop_expressions(mut reader, count: model_keys.len())!
    target := pop_expression(mut reader)!
    implemented := pop_optional(mut reader, present: flag(flags, index: 1))!
    type_parameters := pop_type_parameters(
      mut reader,
      count: type_parameter_count,
    )!
    mut models: List[ModelValue] = []
    index = 0
    while index < model_keys.len() && index < model_values.len()
      invariant index >= 0 {
      mut models.push(
        ModelValue { model: model_keys[index], value: model_values[index] },
      )
      index += 1
    }
    return Definition {
      id,
      public: flag(flags, index: 0),
      form: Impl {
        type_parameters,
        trait_: implemented,
        target,
        models,
        laws,
        derived,
        methods,
      },
    }
  }
  if tag == 5 {
    flags := take_flags(mut reader, bits_: 2)!
    if !flag(flags, index: 1) {
      return refused(reader, message: "a test has no body")
    }
    id := take_declared(mut reader)!
    parameter_count := take(mut reader)!
    parameters := pop_parameters(mut reader, count: parameter_count)!
    return Definition {
      id,
      public: flag(flags, index: 0),
      form: Test { parameters, body: body_to_come() },
    }
  }
  if tag == 6 {
    flags := take_flags(mut reader, bits_: 1)!
    id := take_declared(mut reader)!
    theirs := pop_definition(mut reader)!
    ours := pop_definition(mut reader)!
    return Definition {
      id,
      public: flag(flags, index: 0),
      form: Conflict { ours, theirs },
    }
  }
  if tag == 7 {
    flags := take_flags(mut reader, bits_: 3)!
    id := take_declared(mut reader)!
    type_parameter_count := take(mut reader)!
    parameter_count := take(mut reader)!
    held := pop_expression(mut reader)!
    required := pop_optional(mut reader, present: flag(flags, index: 1))!
    parameters := pop_parameters(mut reader, count: parameter_count)!
    type_parameters := pop_type_parameters(
      mut reader,
      count: type_parameter_count,
    )!
    return Definition {
      id,
      public: flag(flags, index: 0),
      form: Law {
        type_parameters,
        parameters,
        requires_: required,
        holds_: held,
        proof: body_place(flag(flags, index: 2)),
      },
    }
  }
  if tag == 8 {
    flags := take_flags(mut reader, bits_: 1)!
    id := take_declared(mut reader)!
    value := pop_expression(mut reader)!
    declared := pop_expression(mut reader)!
    return Definition {
      id,
      public: flag(flags, index: 0),
      form: Constant { type_: declared, value },
    }
  }
  refused(reader, message: "a node has an unknown tag")
}

/// Reads a node's flags of `bits` bits: none past the last may be set.
fn take_flags(mut reader: Reader, bits_: Int) -> Result[Int, DecodeError] {
  flags := take(mut reader)!
  if flags >= power_of_two(bits_) {
    return refused(reader, message: "a flag past a node's last is set")
  }
  flags
}

/// 2 to the power `bits`.
fn power_of_two(_bits: Int) -> Int where it >= 1 {
  mut value: Int where it >= 1 = 1
  mut index := 0
  while index < _bits {
    value *= 2
    index += 1
  }
  value
}

/// Reads an id a node declares: an index into the ids of this module.
fn take_declared(mut _reader: Reader) -> Result[Id, DecodeError] {
  index := take(mut _reader)!
  if index >= _reader.type_ {
    return refused(
      reader: _reader,
      message: "a declared id's index is past the module's ids",
    )
  }
  match _reader.keys.get(index) {
    Some(key) => key.id,
    None => refused(
      reader: _reader,
      message: "a declared id's index is past the module's ids",
    ),
  }
}

/// Takes the last `count` nodes off the stack as contracts, in order.
fn pop_contracts(
  mut reader: Reader,
  count: Int,
) -> Result[List[Contract], DecodeError] {
  nodes := pop_nodes(mut reader, count)!
  mut taken: List[Contract] = []
  for node in nodes {
    match node {
      ContractNode(present) => mut taken.push(present),
      _ => return refused(
        reader,
        message: "a child is not of the type its place takes",
      ),
    }
  }
  taken
}

/// Takes the last `count` nodes off the stack, in order. The count is
/// checked against the stack.
fn pop_nodes(
  mut reader: Reader,
  count: Int,
) -> Result[List[Node], DecodeError] {
  if count < 0 || count > reader.stack.len() {
    return refused(
      reader,
      message: "a node has more children than nodes were read",
    )
  }
  first := reader.stack.len() - count
  taken := reader.stack[first..reader.stack.len()]
  mut index := 0
  while index < count {
    _ := mut reader.stack.pop()
    index += 1
  }
  taken
}

/// Takes the last node off the stack as an expression.
fn pop_expression(mut _reader: Reader) -> Result[Expression, DecodeError] {
  taken := pop_expressions(reader: mut _reader, count: 1)!
  if taken.len() == 1 {
    taken[0]
  } else {
    refused(reader: _reader, message: "a node lacks a child")
  }
}

/// Takes the last `count` nodes off the stack as expressions, in order.
fn pop_expressions(
  mut reader: Reader,
  count: Int,
) -> Result[List[Expression], DecodeError] {
  nodes := pop_nodes(mut reader, count)!
  mut taken: List[Expression] = []
  for node in nodes {
    match node {
      ExpressionNode(present) => mut taken.push(present),
      _ => return refused(
        reader,
        message: "a child is not of the type its place takes",
      ),
    }
  }
  taken
}

/// Takes the last `count` nodes off the stack as parameters, in order.
fn pop_parameters(
  mut reader: Reader,
  count: Int,
) -> Result[List[Parameter], DecodeError] {
  nodes := pop_nodes(mut reader, count)!
  mut taken: List[Parameter] = []
  for node in nodes {
    match node {
      ParameterNode(present) => mut taken.push(present),
      _ => return refused(
        reader,
        message: "a child is not of the type its place takes",
      ),
    }
  }
  taken
}

/// Takes the last `count` nodes off the stack as type parameters, in order.
fn pop_type_parameters(
  mut reader: Reader,
  count: Int,
) -> Result[List[TypeParameter], DecodeError] {
  nodes := pop_nodes(mut reader, count)!
  mut taken: List[TypeParameter] = []
  for node in nodes {
    match node {
      TypeParameterNode(present) => mut taken.push(present),
      _ => return refused(
        reader,
        message: "a child is not of the type its place takes",
      ),
    }
  }
  taken
}

/// Whether bit `index` of `flags` is set.
fn flag(flags, index: Int) -> Bool {
  flags / power_of_two(index) % 2 == 1
}

/// A body's place when its flag is set.
fn body_place(_present: Bool) -> Option[Expression] {
  if _present {
    body_to_come()
  } else {
    None
  }
}

/// What stands for a body until the bodies section is read.
fn body_to_come() -> Expression {
  Expression { type_: None, form: Continue }
}

/// Reads a foreign language by its position.
fn take_language(mut _reader: Reader) -> Result[ForeignLanguage, DecodeError] {
  position := take(mut _reader)!
  if position == 0 {
    C
  } else if position == 1 {
    Rust
  } else if position == 2 {
    Python
  } else if position == 3 {
    TypeScript
  } else {
    refused(
      reader: _reader,
      message: "a foreign language is past its type's members",
    )
  }
}

/// Takes the last `count` nodes off the stack as definitions, in order.
fn pop_definitions(
  mut reader: Reader,
  count: Int,
) -> Result[List[Definition], DecodeError] {
  nodes := pop_nodes(mut reader, count)!
  mut taken: List[Definition] = []
  for node in nodes {
    match node {
      DefinitionNode(present) => mut taken.push(present),
      _ => return refused(
        reader,
        message: "a child is not of the type its place takes",
      ),
    }
  }
  taken
}

/// Reads a list of keys.
fn take_keys(mut _reader: Reader) -> Result[List[Key], DecodeError] {
  count := take(mut _reader)!
  mut keys: List[Key] = []
  mut index := 0
  while index < count {
    mut keys.push(take_key(mut _reader)!)
    index += 1
  }
  keys
}

/// Reads a key: an index into the id table.
fn take_key(mut _reader: Reader) -> Result[Key, DecodeError] {
  index := take(mut _reader)!
  match _reader.keys.get(index) {
    Some(key) => key,
    None => refused(
      reader: _reader,
      message: "a key's index is past the id table",
    ),
  }
}

/// Reads an `option` of a key.
fn take_optional_key(mut _reader: Reader) -> Result[Option[Key], DecodeError] {
  if take_bool(mut _reader)! {
    key := take_key(mut _reader)!
    Ok(Some(key))
  } else {
    Ok(None)
  }
}

/// Takes the last node off the stack as an expression when `present`.
fn pop_optional(
  mut reader: Reader,
  present: Bool,
) -> Result[Option[Expression], DecodeError] {
  if present {
    taken := pop_expression(mut reader)!
    Ok(Some(taken))
  } else {
    Ok(None)
  }
}

/// Takes the last node off the stack as a definition.
fn pop_definition(mut _reader: Reader) -> Result[Definition, DecodeError] {
  taken := pop_definitions(reader: mut _reader, count: 1)!
  if taken.len() == 1 {
    taken[0]
  } else {
    refused(reader: _reader, message: "a node lacks a child")
  }
}

/// Reads the type of an expression or a pattern: 0, or 1 plus an index
/// into the types read so far, the module's then the definition's own.
fn take_typed(mut _reader: Reader) -> Result[Option[Expression], DecodeError] {
  value := take(mut _reader)!
  if value == 0 {
    return Ok(None)
  }
  index := value - 1
  match _reader.shared.get(index) {
    Some(stored) => Ok(Some(stored)),
    None => match _reader.local.get(index - _reader.shared_total) {
      Some(stored) => Ok(Some(stored)),
      None => refused(
        reader: _reader,
        message: "a type's index is past the types read so far",
      ),
    },
  }
}

/// Reads an expression's fields after its tag, flags and type.
fn read_expression(
  mut reader: Reader,
  tag, flags: Int,
) -> Result[ExpressionForm, DecodeError] {
  if tag == 16 {
    value := take_number(mut reader)!
    return Integer { value }
  }
  if tag == 17 {
    digits := take_number(mut reader)!
    read := read_signed(bytes: reader.bytes, at: reader.at)!
    mut reader.at = read.next
    return Decimal { digits, exponent: read.value }
  }
  if tag == 18 {
    value := take_text(mut reader)!
    return Text { value }
  }
  if tag == 19 {
    binder := take_node_index(mut reader)!
    return Local { binder }
  }
  if tag == 20 {
    key := take_key(mut reader)!
    return Global { key }
  }
  if tag == 21 {
    return SelfType
  }
  if tag == 22 {
    position := take(mut reader)!
    mut target: Target = Value { function: body_to_come() }
    if position == 0 {
      definition := take_key(mut reader)!
      written_as := take_optional_key(mut reader)!
      target = Static { definition, written_as }
    } else if position == 1 {
      type_parameter := take_node_index(mut reader)!
      method := take_key(mut reader)!
      target = Bound { type_parameter, method }
    } else if position == 2 {
      method := take_key(mut reader)!
      target = Dynamic { method }
    } else if position != 3 {
      return refused(
        reader,
        message: "a call's target is past its type's members",
      )
    }
    parameters := take_keys(mut reader)!
    values := pop_expressions(mut reader, count: parameters.len())!
    if position == 3 {
      function := pop_expression(mut reader)!
      target = Value { function }
    }
    mut arguments: List[Argument] = []
    mut index := 0
    while index < parameters.len() && index < values.len()
      invariant index >= 0 {
      mut arguments.push(
        Argument { parameter: parameters[index], value: values[index] },
      )
      index += 1
    }
    return Call { target, arguments }
  }
  if tag == 23 {
    count := take(mut reader)!
    body := pop_expression(mut reader)!
    parameters := pop_parameters(mut reader, count)!
    return Lambda { parameters, body }
  }
  if tag == 24 {
    named := take_key(mut reader)!
    value := pop_expression(mut reader)!
    return Construct { named, value }
  }
  if tag == 25 {
    keys := take_keys(mut reader)!
    values := pop_expressions(mut reader, count: keys.len())!
    base := pop_optional(mut reader, present: flag(flags, index: 0))!
    mut fields: List[FieldValue] = []
    mut index := 0
    while index < keys.len() && index < values.len()
      invariant index >= 0 {
      mut fields.push(FieldValue { field: keys[index], value: values[index] })
      index += 1
    }
    return RecordLiteral { base, fields }
  }
  if tag == 26 {
    count := take(mut reader)!
    elements := pop_expressions(mut reader, count)!
    return Tuple { elements }
  }
  if tag == 27 {
    count := take(mut reader)!
    elements := pop_expressions(mut reader, count)!
    return ListLiteral { elements }
  }
  if tag == 28 {
    field := take_key(mut reader)!
    record := pop_expression(mut reader)!
    return FieldAccess { record, field }
  }
  if tag == 29 {
    index := take(mut reader)!
    tuple := pop_expression(mut reader)!
    return TupleElement { tuple, index }
  }
  if tag == 30 {
    count := take(mut reader)!
    result := pop_expression(mut reader)!
    statements := pop_statements(mut reader, count)!
    return Block { statements, result }
  }
  if tag == 31 {
    otherwise := pop_expression(mut reader)!
    then := pop_expression(mut reader)!
    condition := pop_expression(mut reader)!
    return If { condition, then, otherwise }
  }
  if tag == 32 {
    count := take(mut reader)!
    arms := pop_arms(mut reader, count)!
    name := pop_optional_pattern(mut reader, present: flag(flags, index: 0))!
    subject := pop_expression(mut reader)!
    return Match { subject, name, arms }
  }
  if tag == 33 {
    value := pop_expression(mut reader)!
    return Return { value }
  }
  if tag == 34 {
    loops := take(mut reader)!
    return Break { loops }
  }
  if tag == 35 {
    return Continue
  }
  if tag == 36 || tag == 37 || tag == 38 || tag == 58 {
    right := pop_expression(mut reader)!
    left := pop_expression(mut reader)!
    if tag == 36 {
      return And { left, right }
    }
    if tag == 37 {
      return Or { left, right }
    }
    if tag == 38 {
      return Implies { left, right }
    }
    return Iff { left, right }
  }
  if tag == 39 {
    value := pop_expression(mut reader)!
    return Not { value }
  }
  if tag == 40 {
    pattern := pop_pattern(mut reader)!
    subject := pop_expression(mut reader)!
    return Is { subject, pattern }
  }
  if tag == 41 {
    value := pop_expression(mut reader)!
    return Old { value }
  }
  if tag == 42 {
    value := pop_expression(mut reader)!
    return Comptime { value }
  }
  if tag == 43 {
    count := take(mut reader)!
    fields := pop_fields(mut reader, count)!
    return RecordType { fields, open: flag(flags, index: 0) }
  }
  if tag == 44 {
    count := take(mut reader)!
    elements := pop_expressions(mut reader, count)!
    return TupleType { elements }
  }
  if tag == 45 {
    id := take_declared(mut reader)!
    inner := pop_expression(mut reader)!
    return Named { id, inner }
  }
  if tag == 46 {
    id := take_declared(mut reader)!
    return Atom { id }
  }
  if tag == 47 {
    count := take(mut reader)!
    members := pop_expressions(mut reader, count)!
    return SumType { members }
  }
  if tag == 48 {
    count := take(mut reader)!
    result := pop_expression(mut reader)!
    parameters := pop_parameters(mut reader, count)!
    return FunctionType { parameters, result }
  }
  if tag == 49 {
    predicate := pop_expression(mut reader)!
    base := pop_expression(mut reader)!
    return Refinement { base, predicate }
  }
  if tag == 50 {
    count := take(mut reader)!
    arguments := pop_expressions(mut reader, count)!
    generic := pop_expression(mut reader)!
    return TypeApplication { generic, arguments }
  }
  if tag == 51 {
    count := take(mut reader)!
    choices := pop_expressions(mut reader, count)!
    return Hole { choices }
  }
  if tag == 52 {
    body := pop_expression(mut reader)!
    return Scope { body }
  }
  if tag == 53 {
    task := pop_expression(mut reader)!
    on := pop_optional(mut reader, present: flag(flags, index: 2))!
    stack := pop_optional(mut reader, present: flag(flags, index: 1))!
    return Spawn { supervised_: flag(flags, index: 0), stack, on, task }
  }
  if tag == 54 {
    tasks := pop_expression(mut reader)!
    return Await { tasks }
  }
  if tag == 55 {
    count := take(mut reader)!
    arms := pop_select_arms(mut reader, count)!
    return Select { arms }
  }
  if tag == 56 {
    count := take(mut reader)!
    arms := pop_race_arms(mut reader, count)!
    return Race { arms }
  }
  if tag == 57 {
    behaviour := take_behaviour(mut reader)!
    mocked := pop_expression(mut reader)!
    return Mock { mocked, behaviour }
  }
  if tag == 59 {
    body := pop_expression(mut reader)!
    return Arena { body }
  }
  if tag == 60 {
    body := pop_expression(mut reader)!
    binding := pop_pattern(mut reader)!
    value := pop_expression(mut reader)!
    return Frozen { value, binding, body }
  }
  if tag == 61 {
    return It
  }
  if tag == 62 {
    return SelfValue
  }
  if tag == 63 {
    value := pop_expression(mut reader)!
    return Move { value }
  }
  refused(reader, message: "a node has an unknown tag")
}

/// Reads a literal number.
fn take_number(mut _reader: Reader) -> Result[LiteralNumber, DecodeError] {
  tag := take(mut _reader)!
  if tag == 0 {
    value := take(mut _reader)!
    return Small(value)
  }
  if tag != 1 {
    return refused(
      reader: _reader,
      message: "a literal number is neither small nor large",
    )
  }
  index := take(mut _reader)!
  match _reader.constants.get(index) {
    Some(NumberConstant(content)) => Large(content),
    Some(TextConstant(_)) => refused(
      reader: _reader,
      message: "a number names a constant that is a text",
    ),
    None => refused(
      reader: _reader,
      message: "a constant's index is past the pool",
    ),
  }
}

/// Reads a node index.
fn take_node_index(mut _reader: Reader) -> Result[NodeIndex, DecodeError] {
  index := take(mut _reader)!
  if index < 0 || index >= 4294967296 {
    return refused(
      reader: _reader,
      message: "a node index does not fit 32 bits",
    )
  }
  index
}

/// Takes the last `count` nodes off the stack as statements, in order.
fn pop_statements(
  mut reader: Reader,
  count: Int,
) -> Result[List[Statement], DecodeError] {
  nodes := pop_nodes(mut reader, count)!
  mut taken: List[Statement] = []
  for node in nodes {
    match node {
      StatementNode(present) => mut taken.push(present),
      _ => return refused(
        reader,
        message: "a child is not of the type its place takes",
      ),
    }
  }
  taken
}

/// Takes the last `count` nodes off the stack as arms, in order.
fn pop_arms(mut reader: Reader, count: Int) -> Result[List[Arm], DecodeError] {
  nodes := pop_nodes(mut reader, count)!
  mut taken: List[Arm] = []
  for node in nodes {
    match node {
      ArmNode(present) => mut taken.push(present),
      _ => return refused(
        reader,
        message: "a child is not of the type its place takes",
      ),
    }
  }
  taken
}

/// Takes the last node off the stack as a pattern when `present`.
fn pop_optional_pattern(
  mut reader: Reader,
  present: Bool,
) -> Result[Option[Pattern], DecodeError] {
  if present {
    taken := pop_pattern(mut reader)!
    Ok(Some(taken))
  } else {
    Ok(None)
  }
}

/// Takes the last node off the stack as a pattern.
fn pop_pattern(mut _reader: Reader) -> Result[Pattern, DecodeError] {
  taken := pop_patterns(reader: mut _reader, count: 1)!
  if taken.len() == 1 {
    taken[0]
  } else {
    refused(reader: _reader, message: "a node lacks a child")
  }
}

/// Takes the last `count` nodes off the stack as patterns, in order.
fn pop_patterns(
  mut reader: Reader,
  count: Int,
) -> Result[List[Pattern], DecodeError] {
  nodes := pop_nodes(mut reader, count)!
  mut taken: List[Pattern] = []
  for node in nodes {
    match node {
      PatternNode(present) => mut taken.push(present),
      _ => return refused(
        reader,
        message: "a child is not of the type its place takes",
      ),
    }
  }
  taken
}

/// Takes the last `count` nodes off the stack as fields, in order.
fn pop_fields(
  mut reader: Reader,
  count: Int,
) -> Result[List[Field], DecodeError] {
  nodes := pop_nodes(mut reader, count)!
  mut taken: List[Field] = []
  for node in nodes {
    match node {
      FieldNode(present) => mut taken.push(present),
      _ => return refused(
        reader,
        message: "a child is not of the type its place takes",
      ),
    }
  }
  taken
}

/// Takes the last `count` nodes off the stack as select arms, in order.
fn pop_select_arms(
  mut reader: Reader,
  count: Int,
) -> Result[List[SelectArm], DecodeError] {
  nodes := pop_nodes(mut reader, count)!
  mut taken: List[SelectArm] = []
  for node in nodes {
    match node {
      SelectArmNode(present) => mut taken.push(present),
      _ => return refused(
        reader,
        message: "a child is not of the type its place takes",
      ),
    }
  }
  taken
}

/// Takes the last `count` nodes off the stack as race arms, in order.
fn pop_race_arms(
  mut reader: Reader,
  count: Int,
) -> Result[List[RaceArm], DecodeError] {
  nodes := pop_nodes(mut reader, count)!
  mut taken: List[RaceArm] = []
  for node in nodes {
    match node {
      RaceArmNode(present) => mut taken.push(present),
      _ => return refused(
        reader,
        message: "a child is not of the type its place takes",
      ),
    }
  }
  taken
}

/// Reads a mock's behaviour by its position.
fn take_behaviour(mut _reader: Reader) -> Result[MockBehaviour, DecodeError] {
  position := take(mut _reader)!
  if position == 0 {
    DoesNothing
  } else if position == 1 {
    Ghost
  } else if position == 2 {
    Generated
  } else {
    refused(
      reader: _reader,
      message: "a mock's behaviour is past its type's members",
    )
  }
}

/// Reads a statement's fields after its tag.
fn read_statement(
  mut reader: Reader,
  tag: Int,
) -> Result[Statement, DecodeError] {
  if tag == 64 {
    value := pop_expression(mut reader)!
    pattern := pop_pattern(mut reader)!
    return Bind { pattern, value }
  }
  if tag == 65 {
    value := pop_expression(mut reader)!
    place := pop_expression(mut reader)!
    return Assign { place, value }
  }
  if tag == 66 {
    invariant_count := take(mut reader)!
    decreasing_count := take(mut reader)!
    body := pop_expression(mut reader)!
    decreasing := pop_expressions(mut reader, count: decreasing_count)!
    invariants := pop_expressions(mut reader, count: invariant_count)!
    condition := pop_expression(mut reader)!
    return While { condition, invariants, decreases_: decreasing, body }
  }
  if tag == 67 {
    flags := take_flags(mut reader, bits_: 1)!
    invariant_count := take(mut reader)!
    decreasing_count := take(mut reader)!
    body := pop_expression(mut reader)!
    decreasing := pop_expressions(mut reader, count: decreasing_count)!
    invariants := pop_expressions(mut reader, count: invariant_count)!
    iterable := pop_expression(mut reader)!
    pattern := pop_pattern(mut reader)!
    return For {
      pattern,
      iterable,
      invariants,
      decreases_: decreasing,
      unrolled: flag(flags, index: 0),
      body,
    }
  }
  if tag == 68 {
    flags := take_flags(mut reader, bits_: 1)!
    proof := pop_optional(mut reader, present: flag(flags, index: 0))!
    condition := pop_expression(mut reader)!
    return Assert { condition, proof }
  }
  if tag == 69 {
    value := pop_expression(mut reader)!
    return Evaluate { value }
  }
  if tag == 70 {
    value := pop_expression(mut reader)!
    return Debug { value }
  }
  if tag == 71 {
    flags := take_flags(mut reader, bits_: 1)!
    count := take(mut reader)!
    laws := pop_expressions(mut reader, count)!
    return Simplify { laws, once_: flag(flags, index: 0) }
  }
  if tag == 72 {
    used := pop_expression(mut reader)!
    return Fact { law_: used }
  }
  if tag == 73 {
    functions := take_keys(mut reader)!
    return Unfold { functions }
  }
  if tag == 74 {
    value := pop_expression(mut reader)!
    return Witness { value }
  }
  if tag == 75 {
    flags := take_flags(mut reader, bits_: 1)!
    condition := pop_optional(mut reader, present: flag(flags, index: 0))!
    return Assume { condition }
  }
  if tag == 76 {
    proof := pop_expression(mut reader)!
    condition := pop_expression(mut reader)!
    return Lemma { condition, proof }
  }
  if tag == 77 {
    count := take(mut reader)!
    mut relations: List[Key] = []
    mut proven: List[Bool] = []
    mut index := 0
    while index < count {
      mut relations.push(take_key(mut reader)!)
      mut proven.push(take_bool(mut reader)!)
      index += 1
    }
    mut reversed: List[CalcStep] = []
    index = relations.len()
    while index > 0 && index <= relations.len() && index <= proven.len()
      decreases index {
      index -= 1
      proof := pop_optional(mut reader, present: proven[index])!
      value := pop_expression(mut reader)!
      mut reversed.push(CalcStep { relation: relations[index], value, proof })
    }
    first := pop_expression(mut reader)!
    mut steps: List[CalcStep] = []
    index = reversed.len()
    while index > 0 && index <= reversed.len()
      decreases index {
      index -= 1
      mut steps.push(reversed[index])
    }
    return Calc { first, steps }
  }
  if tag == 78 {
    procedure := take_procedure(mut reader)!
    return Decide { procedure }
  }
  refused(reader, message: "a node has an unknown tag")
}

/// Reads a decision procedure by its position.
fn take_procedure(mut _reader: Reader) -> Result[Procedure, DecodeError] {
  position := take(mut _reader)!
  if position == 0 {
    Arithmetic
  } else if position == 1 {
    Nonlinear
  } else if position == 2 {
    Bits
  } else if position == 3 {
    Compute
  } else if position == 4 {
    Auto
  } else {
    refused(reader: _reader, message: "a procedure is past its type's members")
  }
}

/// Reads a pattern's fields after its tag, flags and type.
fn read_pattern(
  mut reader: Reader,
  tag, flags: Int,
) -> Result[PatternForm, DecodeError] {
  if tag == 80 {
    return Wildcard
  }
  if tag == 81 {
    return Binding { mutable: flag(flags, index: 0) }
  }
  if tag == 82 {
    value := pop_expression(mut reader)!
    return LiteralPattern { value }
  }
  if tag == 83 {
    named := take_key(mut reader)!
    inner := pop_pattern(mut reader)!
    return NamedPattern { named, inner }
  }
  if tag == 84 {
    keys := take_keys(mut reader)!
    patterns := pop_patterns(mut reader, count: keys.len())!
    mut fields: List[FieldPattern] = []
    mut index := 0
    while index < keys.len() && index < patterns.len()
      invariant index >= 0 {
      mut fields.push(
        FieldPattern { field: keys[index], pattern: patterns[index] },
      )
      index += 1
    }
    return RecordPattern { fields, rest: flag(flags, index: 0) }
  }
  if tag == 85 {
    count := take(mut reader)!
    elements := pop_patterns(mut reader, count)!
    return TuplePattern { elements }
  }
  if tag == 86 {
    binding := pop_optional_pattern(mut reader, present: flag(flags, index: 0))!
    tested := pop_expression(mut reader)!
    return TypeTest { tested, binding }
  }
  if tag == 87 {
    count := take(mut reader)!
    patterns := pop_patterns(mut reader, count)!
    return Alternatives { patterns }
  }
  if tag == 88 {
    count := take(mut reader)!
    rest := pop_optional_pattern(mut reader, present: flag(flags, index: 0))!
    elements := pop_patterns(mut reader, count)!
    return ListPattern { elements, rest }
  }
  refused(reader, message: "a node has an unknown tag")
}

/// Reads the fields of a parameter, type parameter, field, arm or contract.
fn read_part(mut reader: Reader, tag: Int) -> Result[Node, DecodeError] {
  if tag == 96 {
    flags := take_flags(mut reader, bits_: 1)!
    mut id: Option[Id] = None
    if take_bool(mut reader)! {
      id = Some(take_declared(mut reader)!)
    }
    mode := take_mode(mut reader)!
    default := pop_optional(mut reader, present: flag(flags, index: 0))!
    declared := pop_expression(mut reader)!
    return ParameterNode(Parameter { id, type_: declared, mode, default })
  }
  if tag == 97 {
    flags := take_flags(mut reader, bits_: 1)!
    count := take(mut reader)!
    variance := take_variance(mut reader)!
    default := pop_optional(mut reader, present: flag(flags, index: 0))!
    bounds := pop_expressions(mut reader, count)!
    declared := pop_expression(mut reader)!
    return TypeParameterNode(
      TypeParameter { type_: declared, bounds, variance, default },
    )
  }
  if tag == 98 {
    flags := take_flags(mut reader, bits_: 2)!
    id := take_declared(mut reader)!
    default := pop_optional(mut reader, present: flag(flags, index: 1))!
    declared := pop_expression(mut reader)!
    return FieldNode(
      Field { id, public: flag(flags, index: 0), type_: declared, default },
    )
  }
  if tag == 99 {
    flags := take_flags(mut reader, bits_: 1)!
    body := pop_expression(mut reader)!
    condition := pop_optional(mut reader, present: flag(flags, index: 0))!
    pattern := pop_pattern(mut reader)!
    return ArmNode(Arm { pattern, condition, body })
  }
  if tag == 100 {
    flags := take_flags(mut reader, bits_: 1)!
    condition := pop_expression(mut reader)!
    return ContractNode(
      Contract { assumed_: flag(flags, index: 0), form: Requires { condition } },
    )
  }
  if tag == 101 {
    flags := take_flags(mut reader, bits_: 1)!
    condition := pop_expression(mut reader)!
    return ContractNode(
      Contract { assumed_: flag(flags, index: 0), form: Ensures { condition } },
    )
  }
  if tag == 102 {
    flags := take_flags(mut reader, bits_: 1)!
    count := take(mut reader)!
    measures := pop_expressions(mut reader, count)!
    return ContractNode(
      Contract { assumed_: flag(flags, index: 0), form: Decreases { measures } },
    )
  }
  if tag == 103 {
    flags := take_flags(mut reader, bits_: 1)!
    body := pop_expression(mut reader)!
    binding := pop_optional_pattern(mut reader, present: flag(flags, index: 0))!
    operation := pop_expression(mut reader)!
    return SelectArmNode(SelectArm { operation, binding, body })
  }
  if tag == 104 {
    flags := take_flags(mut reader, bits_: 2)!
    body := pop_expression(mut reader)!
    binding := pop_optional_pattern(mut reader, present: flag(flags, index: 1))!
    task := pop_expression(mut reader)!
    return RaceArmNode(
      RaceArm { supervised_: flag(flags, index: 0), task, binding, body },
    )
  }
  refused(reader, message: "a node has an unknown tag")
}

/// Reads a parameter mode by its position.
fn take_mode(mut _reader: Reader) -> Result[ParameterMode, DecodeError] {
  position := take(mut _reader)!
  if position == 0 {
    Plain
  } else if position == 1 {
    Mutable
  } else if position == 2 {
    Capability
  } else if position == 3 {
    AtComptime
  } else {
    refused(
      reader: _reader,
      message: "a parameter mode is past its type's members",
    )
  }
}

/// Reads a variance by its position.
fn take_variance(mut _reader: Reader) -> Result[Variance, DecodeError] {
  position := take(mut _reader)!
  if position == 0 {
    Covariant
  } else if position == 1 {
    Contravariant
  } else if position == 2 {
    Invariant
  } else {
    refused(reader: _reader, message: "a variance is past its type's members")
  }
}

/// A definition with each body's place filled from the source, in the
/// order of `nodes.bodies`.
fn with_bodies(definition: Definition, mut source: BodySource) -> Definition {
  match definition.form {
    Function { type_parameters, parameters, result, contracts, body } => Definition {
      ...definition,
      form: Function {
        type_parameters,
        parameters,
        result,
        contracts,
        body: filled(place: body, mut source),
      },
    },
    Test { parameters, .. } => Definition {
      ...definition,
      form: Test { parameters, body: next_body(mut source) },
    },
    Law { type_parameters, parameters, requires_: required, holds_: held, proof } => Definition {
      ...definition,
      form: Law {
        type_parameters,
        parameters,
        requires_: required,
        holds_: held,
        proof: filled(place: proof, mut source),
      },
    },
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => {
      mut filled_laws: List[Definition] = []
      for stated in laws {
        mut filled_laws.push(with_bodies(definition: stated, mut source))
      }
      mut filled_methods: List[Definition] = []
      for method in methods {
        mut filled_methods.push(with_bodies(definition: method, mut source))
      }
      Definition {
        ...definition,
        form: Trait {
          type_parameters,
          supertraits,
          models,
          contracts,
          laws: filled_laws,
          methods: filled_methods,
        },
      }
    },
    Impl { type_parameters, trait_: implemented, target, models, laws, derived, methods } => {
      mut filled_laws: List[LawProof] = []
      for stated in laws {
        mut filled_laws.push(
          LawProof {
            law_: stated.law_,
            proof: filled(place: stated.proof, mut source),
          },
        )
      }
      mut filled_methods: List[Definition] = []
      for method in methods {
        mut filled_methods.push(with_bodies(definition: method, mut source))
      }
      Definition {
        ...definition,
        form: Impl {
          type_parameters,
          trait_: implemented,
          target,
          models,
          laws: filled_laws,
          derived,
          methods: filled_methods,
        },
      }
    },
    Conflict { ours, theirs } => {
      filled_ours := with_bodies(definition: ours, mut source)
      filled_theirs := with_bodies(definition: theirs, mut source)
      Definition {
        ...definition,
        form: Conflict { ours: filled_ours, theirs: filled_theirs },
      }
    },
    _ => definition,
  }
}

/// A body's place filled from the source when it has one.
fn filled(
  place: Option[Expression],
  mut source: BodySource,
) -> Option[Expression] {
  match place {
    Some(_) => next_body(mut source),
    None => None,
  }
}

/// The next body of a source; `body_to_come` past its last.
fn next_body(mut _source: BodySource) -> Expression {
  place := _source.next
  mut _source.next = place + 1
  if place >= 0 && place < _source.bodies.len() {
    _source.bodies[place]
  } else {
    body_to_come()
  }
}

/// The first offset where two buffers differ, or the shorter one's length.
fn first_difference(left, right: List[Int]) -> Int {
  mut index := 0
  while index < left.len() && index < right.len()
    invariant index >= 0 {
    if left[index] != right[index] {
      return index
    }
    index += 1
  }
  index
}

/// The hashes a file's entries hold, as read; none for a file that can't
/// be read.
pub fn stored_hashes(bytes: List[Byte], path: ModulePath) -> List[EntryHashes] {
  match parse_file(bytes: as_buffer(bytes), path) {
    Ok(parsed) => parsed.hashes,
    Err(_) => [],
  }
}

/// The tree of the module a file at `path` holds.
pub fn decode_module(
  bytes: List[Byte],
  path: ModulePath,
) -> Result[Module, DecodeError] {
  stored := decode_file(bytes, path)!
  stored.module
}

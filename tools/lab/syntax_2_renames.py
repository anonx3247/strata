"""Trial 9 follow-up: the names that clash with SPEC.md §1.3's keywords, and what each becomes.

`rename(who, word, line)` gives the new name for the keyword `word` used as a name on
`line` of the module or case text `who` (`compiler:codegen`, `std:json`, `case:NAME`).
A rule is (where, word, line pattern, new name); the first that matches wins.
"""
import re

# (where: a regex on `who`; word; a regex on the line, or None; the new name)
RULES = [
    # from: an index a range starts at -> start; where something comes from -> source
    (r"^compiler:main$", "from", r"LogOptions|JInt\(from\)", "start"),
    (r"^runtime/", "from", r"str_replace|str_split\(s, from", "pattern"),
    (r"^runtime/", "from", None, "start"),
    (r"^compiler:(highlight|binary|roots|resolve|diff|check)$", "from", None, "start"),
    (r"^compiler:checked$", "from", None, "starts"),
    (r"^std:(regex|http)$", "from", None, "start"),
    (r"^core:list$", "from", r"I64|slot\(from|to - from|\+ from", "start"),
    (r"^core:(int|str|float|rt)$", "from", None, "start"),
    (r"^core:real$|^std:(sqlite|json|toml)$", "from", r"Real\.from|fn from\(", "from_int"),
    (r"^core:builtins$", "from", r"replace", "pattern"),
    (r"", "from", None, "source"),
    # by
    (r"^compiler:termination$", "by", r"Dict\[|insert\(m|^\s*by$", "callers"),
    (r"^compiler:termination$", "by", None, "reasons"),
    (r"^compiler:smt$", "by", r"Dict \{ t:|replace_terms", "replacements"),
    (r"^compiler:smt$", "by", None, "callers"),
    (r"^compiler:", "by", None, "via"),
    (r"^compiler:walk$", "by", None, "replacement"),
    (r"", "by", r"Heap\.by|fn by\[", "by_key"),
    (r"^core:int$", "by", None, "shift"),
    (r"^examples/tasks:", "by", None, "claimant"),
    (r"^case:build-a_programs_own_iterator", "by", None, "taker"),
    (r"^case:smt-", "by", None, "worker"),
    (r"", "by", None, "amount"),
    # with
    (r"^compiler:main$", "with", None, "bindings"),
    (r"^compiler:eval$", "with", None, "joined"),
    (r"", "with", r"Heap\.with|fn with\(order", "by_order"),
    (r"^examples/agent\.strata:", "with", None, "given"),
    (r"", "with", None, "inserted"),
    # model
    (r"^compiler:smt$", "model", None, "found_model"),
    (r"^compiler:tour$", "model", None, "state"),
    (r"^std:agent$", "model", None, "model_name"),
    (r"^examples/agent\.strata:", "model", None, "assistant"),
    (r"^examples/todos:", "model", None, "state"),
    (r"", "model", r"^from model use", "task_model"),
    (r"", "model", None, "state"),
    # distinct
    (r"^compiler:unique$", "distinct", None, "distinct_names"),
    (r"^examples/", "distinct", None, "distinct_count"),
    (r"", "distinct", None, "is_distinct"),
    # select
    (r"^examples/todos:", "select", None, "select_element"),
    (r"^compiler:", "select", None, "selected"),
    (r"^std:web$", "select", None, "select_element"),
    (r"", "select", None, "fetch"),
    # type (std.typing.Field.type)
    (r"", "type", None, "field_type"),
    # bits
    (r"^compiler:eval$", "bits", None, "width"),
    (r"^compiler:binary$", "bits", None, "low_bits"),
    (r"^core:gen$", "bits", None, "word"),
    (r"^core:builtins$", "bits", None, "word"),
    (r"^core:int$", "bits", None, "shift"),
    (r"", "bits", None, "bit_count"),
    # arena
    (r"^core:run$", "arena", None, "current"),
    (r"^compiler:smt$", "arena", None, "term_store"),
    (r"", "arena", None, "in_arena"),
    (r"", "cap", None, "capacity"),
    # holds
    (r"^compiler:derive$", "holds", None, "condition"),
    (r"", "holds", None, "holds_for"),
    (r"^compiler:main$", "assumed", r"methods\.assumed", "is_assumed"),
    (r"^compiler:main$", "assumed", None, "assumed_by"),
    (r"", "assumed", None, "is_assumed"),
    # once
    (r"^compiler:(main|smt)$", "once", None, "only_once"),
    (r"^compiler:codegen$", "once", None, "once_index"),
    (r"^compiler:views$", "once", None, "appears_once"),
    (r"^compiler:contracts$", "once", None, "one_pass"),
    (r"", "once", None, "once_bound"),
    (r"", "race", None, "conflict"),
    (r"", "lemma", None, "is_lemma"),
    (r"", "debug", None, "debug_text"),
    (r"", "blocking", None, "is_blocking"),
    (r"", "unfold", None, "unfolded"),
    (r"^compiler:smt$", "supervised", None, "supervised_value"),
    (r"", "supervised", None, "is_supervised"),
    (r"", "derive", None, "derive_impl"),
    (r"", "frozen", None, "stopped"),
    (r"^compiler:codegen$", "pure", None, "pure_names"),
    (r"^compiler:smt$", "pure", None, "is_pure"),
    (r"", "pure", None, "plain"),
    (r"", "assume", None, "add_assumption"),
    (r"", "witness", None, "witness_term"),
    (r"", "calc", None, "calculation"),
    (r"", "old", None, "previous"),
]

def rename(who, word, line):
    for where, w, pat, new in RULES:
        if w == word and re.search(where, who) and (pat is None or re.search(pat, line)):
            return new
    raise KeyError((who, word))

# A keyword the lab parser reads through its identifier path: not a name.
def keyword_use(word, line, col):
    before = line[:col - 1]
    after = line[col - 1 + len(word):]
    if before.endswith("."):
        return False
    if word == "from" and re.match(r"^\s*$", before) and re.match(r"^ [A-Za-z_][\w.]* use\b", after):
        return True
    if word == "old" and re.match(r"^ +[A-Za-z_(]", after) and not re.match(r"^ +(is|or|and|in|as|else|where|with|by|then)\b", after):
        return True
    if word in ("race", "calc", "select") and re.match(r"^ *\{", after):
        return True
    if word == "supervised" and re.match(r"^ +[a-z]", after) and not re.match(r"^ +(or|and|then)\b", after):
        return True
    return False

# Modules whose names are keywords: (package folder, old module, new module).
MODULE_RENAMES = [("compiler", "derive", "deriving"), ("examples/tasks", "model", "task_model"), ("tests/data/graph/tasks", "model", "task_model")]

def module_rename(who, word, line, col):
    """The new name of a module named `word` in an import on `line`, or None."""
    before = line[:col - 1]
    if not (re.match(r"^\s*(pub )?from $", before) or re.match(r"^\s*(pub )?use $", before)):
        return None
    return word

def module_qualifier(who, word, line, col):
    """Whether `word` on `line` is a module renamed with its file (MODULE_RENAMES), as a qualifier."""
    after = line[col - 1 + len(word):]
    return after.startswith(".") and any(who.startswith(p + ":") and word == old for p, old, _ in MODULE_RENAMES)

#!/usr/bin/env python3
"""flat-bench.py STRATA [BUILD FLAGS...]: `Flat` against a tree of boxes (SPEC.md 12.13): builds each bench from the repository's root, runs it 3 times, and prints the median instructions and peak memory, boxed then flat."""
import os, re, subprocess, sys, tempfile

BOXED = r'''//! A tree built and hashed.

use std.io.Console

type Term =
  | Number { value: s64 }
  | Sum { left: Term, right: Term }
  | Negated { inner: Term }

fn built(depth: s64) -> Term {
  if depth < 2 {
    Number { value: depth }
  } else if depth % 5 == 0 {
    Negated { inner: built(depth: depth - 1) }
  } else {
    Sum { left: built(depth: depth - 1), right: built(depth: depth - 2) }
  }
}

fn hashed(term: Term) -> s64 {
  match term {
    Number { value } => value.wrapping_mul(31).wrapping_add(7),
    Sum { left, right } => hashed(term: left).wrapping_mul(33).wrapping_add(hashed(term: right)),
    Negated { inner } => hashed(term: inner).wrapping_mul(17).wrapping_add(1),
  }
}

fn main(cap console: Console) {
  mut total: s64 = 0
  for _ in 0..ROUNDS {
    tree := built(depth: DEPTH)
    for _ in 0..HASHES {
      total = total.wrapping_add(hashed(term: tree))
    }
  }
  console.print(f"{total}")
}
'''

FLAT = r'''//! A tree built and hashed.

use std.io.Console

type Term =
  | Number { value: s64 }
  | Sum { left: Term, right: Term }
  | Negated { inner: Term }

fn built(mut tree: Flat[Term, Never], depth: s64) -> u32 {
  if depth < 2 {
    mut tree.push(node: Number { value: depth })
  } else if depth % 5 == 0 {
    inner := built(mut tree, depth: depth - 1)
    mut tree.push(node: Negated { inner })
  } else {
    left := built(mut tree, depth: depth - 1)
    right := built(mut tree, depth: depth - 2)
    mut tree.push(node: Sum { left, right })
  }
}

fn hashed(tree: Flat[Term, Never], id: u32) -> s64 {
  match tree[id] {
    Number { value } => value.wrapping_mul(31).wrapping_add(7),
    Sum { left, right } => hashed(tree, id: left).wrapping_mul(33).wrapping_add(
      hashed(tree, id: right),
    ),
    Negated { inner } => hashed(tree, id: inner).wrapping_mul(17).wrapping_add(1),
  }
}

fn main(cap console: Console) {
  mut total: s64 = 0
  for _ in 0..ROUNDS {
    mut tree: Flat[Term, Never] = flat.empty()
    root := built(mut tree, depth: DEPTH)
    for _ in 0..HASHES {
      total = total.wrapping_add(hashed(tree, id: root))
    }
  }
  console.print(f"{total}")
}
'''

SHAPES = ["{ value: s64 }","{ inner: T }","{ left: T, right: T }","{ first: T, second: T, third: T }","{ label: String, inner: T }"]
def many_kinds(n,flat,hashes):
    # leaves: shapes 0; others by depth
    L=['//! A tree of %d node kinds built and hashed.'%n,'','use std.io.Console','','/// A tree.','type Tree =']
    for i in range(n): L.append('  | Kind%d %s'%(i,SHAPES[i % 5].replace('T','Tree')))
    L.append('')
    def mk(i,depth):
        s=i%5
        b=lambda d: ('built(mut tree, depth: depth - %d, turn: turn + %d)'%(d,d)) if flat else ('built(depth: depth - %d, turn: turn + %d)'%(d,d))
        f=[[],['inner'],['left','right'],['first','second','third'],['inner']][s]
        pre=['      %s := %s'%(x,b(k+1)) for k,x in enumerate(f)]
        v={0:'{ value: turn }',1:'{ inner }',2:'{ left, right }',3:'{ first, second, third }',4:'{ label: "label", inner }'}[s]
        e='Kind%d %s'%(i,v)
        return pre+['      '+('mut tree.push(node: %s)'%e if flat else e)]
    per=n//5
    if flat: L.append('fn built(mut tree: Flat[Tree, Never], depth, turn: s64) -> u32 {')
    else: L.append('fn built(depth, turn: s64) -> Tree {')
    L.append('  match if depth < 1 { turn %% %d * 5 } else { turn %% %d * 5 + 1 + turn %% 4 } {'%(per,per))
    for i in range(n):
        L.append('    %s => {'%i); L+=mk(i,0); L.append('    },')
    L.append('    _ => panic("no such kind"),'); L.append('  }'); L.append('}'); L.append('')
    if flat: L.append('fn hashed(tree: Flat[Tree, Never], id: u32) -> s64 {\n  match tree[id] {'); h=lambda x:'hashed(tree, id: %s)'%x
    else: L.append('fn hashed(tree: Tree) -> s64 {\n  match tree {'); h=lambda x:'hashed(tree: %s)'%x
    for i in range(n):
        s=i%5;m=2*i+3
        pat,ex={0:('value','value.wrapping_mul(%d)'%m),1:('inner',h('inner')+'.wrapping_mul(%d)'%m),
          2:('left, right',h('left')+'.wrapping_mul(%d).wrapping_add(%s)'%(m,h('right'))),
          3:('first, second, third',h('first')+'.wrapping_mul(%d).wrapping_add(%s).wrapping_mul(5).wrapping_add(%s)'%(m,h('second'),h('third'))),
          4:('label, inner',h('inner')+'.wrapping_mul(%d).wrapping_add(if label.byte_len() > 2 { 1 } else { 0 })'%m)}[s]
        L.append('    Kind%d { %s } => %s,'%(i,pat,ex))
    L+=['  }','}','','fn main(cap console: Console) {','  mut total: s64 = 0','  for _ in 0..ROUNDS {']
    if flat: L+=['    mut tree: Flat[Tree, Never] = flat.empty()','    root := built(mut tree, depth: DEPTH, turn: 0)'];a='tree, id: root'
    else: L+=['    tree := built(depth: DEPTH, turn: 0)'];a='tree'
    L+=['    for _ in 0..%d {'%hashes,'      total = total.wrapping_add(hashed(%s))'%a,'    }','  }','  console.print(f"{total}")','}','']
    return '\n'.join(L)


def filled(text, rounds, depth, hashes):
    return text.replace("ROUNDS", str(rounds)).replace("DEPTH", str(depth)).replace("HASHES", str(hashes))


def measured(folder, name, text):
    at = os.path.join(folder, name)
    os.makedirs(at)
    open(at + "/main.strata", "w").write(text)
    open(at + "/strata.toml", "w").write('code_generation = "O1"\n\n[package]\nname = "%s"\n' % name)
    program = at + "/program"
    subprocess.run([sys.argv[1], "build", at, *sys.argv[2:], "-o", program], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    runs = []
    for _ in range(3):
        run = subprocess.run(["/usr/bin/time", "-l", program], check=True, capture_output=True, text=True)
        count = lambda what: int(re.search(r"(\d+)\s+" + what, run.stderr).group(1))
        runs.append((count("instructions retired"), count("peak memory"), run.stdout))
    return sorted(runs)[1]


with tempfile.TemporaryDirectory() as folder:
    benches = []
    for title, *sizes in [("small trees, 5 hashes", 40, 22, 5), ("small trees, 25 hashes", 40, 22, 25), ("large tree, 1 hash", 1, 31, 1), ("large tree, 25 hashes", 1, 31, 25)]:
        benches.append((title, filled(BOXED, *sizes), filled(FLAT, *sizes)))
    for kinds in (5, 100):
        for hashes in (1, 21):
            texts = [filled(many_kinds(kinds, flat, hashes), 10, 25, hashes) for flat in (0, 1)]
            benches.append((f"{kinds} kinds, {hashes} hashes", *texts))
    for place, (title, boxed, flat) in enumerate(benches):
        one = measured(folder, f"boxed{place}", boxed)
        two = measured(folder, f"flat{place}", flat)
        same = "" if one[2] == two[2] else "  DIFFERENT RESULTS"
        print(f"{title:24} {one[0] / 1e9:.3f} / {two[0] / 1e9:.3f} G instructions, {one[1] / 1e6:.2f} / {two[1] / 1e6:.2f} MB{same}", flush=True)

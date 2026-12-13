# Strata docs

What is built, how it is built, and what it costs. The language itself is [SPEC.md](../SPEC.md); the guide for newcomers is the site, [strata-lang.dev/docs](https://strata-lang.dev/docs/) (`site/docs`).

- [language.md](language.md): the language as the compiler accepts it, in short, and what is not built yet.
- [verification.md](verification.md): `strata verify`: obligations, the three rungs, fuzzing, the proof cache, certificates.
- [allocators.md](allocators.md): arenas, pools and allocators of your own: when to use each, and what each costs.
- [tools.md](tools.md): the `strata` command.
- [internals.md](internals.md): the compiler's parts, core, std and the runtime.
- [testing.md](testing.md): `tools/check.sh` and the examples.
- [std/](std/README.md): the standard library, module by module.

# Contributor instructions

The repository has one standing rule, and it applies to every agent, assistant or
developer:

**Every change ships to the Android app and the Windows desktop app in the same
commit, at the same quality.**

The complete instructions live in [`AGENTS.md`](../AGENTS.md) at the repository
root — read it before touching any code. In short:

- shared behaviour goes to `src/core` / `src/data`, never into a single platform
  adapter;
- a platform capability extends `src/platform/types.ts` and is implemented by
  every adapter (`web`, `androidAdapter`, `electronAdapter`);
- the printed page (canvas, PNG/PDF, Word) always comes from
  `src/core/template` and `src/core/docx`, so both shells print the same sheet;
- the GitHub release contract in `src/core/releases.ts` feeds both
  `androidUpdater.ts` and `desktopUpdater.ts` + `electron/main.cjs`;
- tests cover the shared code, and `npm run verify` must pass before pushing;
- no patching: fix the cause, never the test.

`tests/parityPolicy.test.ts` enforces that this rule stays documented, and
`tests/desktopParity.test.ts` enforces the Windows side of it.

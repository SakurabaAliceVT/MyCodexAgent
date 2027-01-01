# Case routing and release boundary

This is a planning estimate, not a change to formal acceptance. A means formally executable entirely in Codex Cloud under approved requirements; B means cloud preflight plus Windows supplement; C means Windows required; D means applicability or platform is unresolved. `docs/testDesign.md` specifies Windows 11 x64 as a common condition, so no whole case is declared A based solely on this plan.

| Case | Class | Scope and boundary |
| --- | --- | --- |
| V01–V04 | B | Cross-platform parsing and inventory preflight; Windows conditions remain |
| V05–V08 | D | Cloud Agent, Skill, model and MCP availability and required Windows surfaces need confirmation |
| V09–V10 | B | Portable state tests are preflight; Windows behavior remains |
| V11 | C | Windows ACL, ownership, path boundaries and applicable account separation |
| V12 | C | Windows dispatcher, event identity, timing and synchrony require actual evidence |
| V13–V14 | B | Portable checks are preflight; Windows and coverage requirements remain |
| V15 | B | CI logic can be preflighted; required Windows runner and workflow behavior need evidence |
| V16–V17 | B | Linux consumer preflight; each Windows and existing-configuration condition remains |
| V18 | C | Windows profiles and applicable CLI, Desktop and IDE integration |
| V19–V21 | D | Actual models, permissions, independent review and enforcement boundaries need confirmation |
| V22–V23 | D | Specified model, effort and independent review availability are unverified |
| V24 | D | Manual release decision, not a cloud test |

Windows-specific subjects include ACLs, owner and reparse checks, profiles, Desktop and IDE, Visual Studio/MSVC diagnostics, actual Hook dispatch, and safe cleanup. Use a separate OS user only where the formal requirement calls for it. Linux evidence does not prove Windows behavior. Retain all original evidence. Transfer only authorized evidence, verify hashes and restoration before any separately approved cleanup.

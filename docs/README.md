# RV-RT Engineering Documentation

| Folder | Contents |
|---|---|
| [01-requirements](./01-requirements/) | IP/System Requirements Specification (DOC-02), baseline spec working sheet, assumptions and risks |
| [02-architecture-decisions](./02-architecture-decisions/) | Architecture decision records |
| [03-top-level-architecture](./03-top-level-architecture/) | Architecture specification |
| [04-microarchitecture-design](./04-microarchitecture-design/) | Per-stage microarchitecture specs, e.g. [id-stage](./04-microarchitecture-design/id-stage/) |
| [05-verification-validation](./05-verification-validation/) | Verification plan |
| [06-integration-bringup](./06-integration-bringup/) | Integration guide |
| [07-release-package](./07-release-package/) | Release package |
| [references](./references/) | External reference manuals (RISC-V ISA, CV32E40P) |

## Editing specs

Each spec's Markdown (`.md`) file is the master copy. A PDF next to it is generated output: edit the `.md`, then rebuild the PDF (needs pandoc and Edge or Chrome):

```bash
scripts/spec-pdf/build_spec_pdf.sh "docs/04-microarchitecture-design/id-stage/ID (Decode) Stage Specification.md"
```

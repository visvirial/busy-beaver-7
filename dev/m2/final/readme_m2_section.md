## Scan results (M2, finished)

| result of the GPU scan (2^30 steps) | machines | share |
|---|---:|---:|
| translated cyclers (`TC`) | 232,846 | 1.839% |
| cyclers (`CYCLER`) | 292 | 0.002% |
| halting (`HALT`, see [halters/](halters/)) | 5,997 | 0.047% |
| undecided | 12,422,945 | 98.111% |
| total | 12,662,080 | 100% |

Every `TC`/`CYCLER` certificate was re-checked by an independent CPU checker (0 rejected), and every `HALT` row by an
independent exact simulator (0 mismatches). The Coq proofs of the `TC`/`CYCLER` machines are tracked in the Status section.

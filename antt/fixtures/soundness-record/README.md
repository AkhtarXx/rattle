# Known-open soundness-record regression fixtures

These files reproduce small, self-contained cases of rows that
`docs/soundness-record.md` still lists as **open**. They are kept outside
`fixtures/surface/{accept,reject}/` on purpose: `crates/antt/tests/fixture_gate.rs`
has no expected-failure/known-open mechanism, so placing a currently-wrong
verdict under a gated tree would make the existing fixture gate fail.

Each file carries the usual `-- expect:` header for its **expected-after-fix**
verdict, plus comments stating the row and the **current** (open-bug) behavior.
Do not move a file into `fixtures/surface/` until the row is cured; at that
point the header is already the verdict the gate should enforce.

| file | row | current behavior | expected after fix |
|---|---|---|---|
| `E145-ShownBodyElimCaseNamesPrivateConstructor.antt` | E145 (open listed, N) | accepted (`4 declaration(s) admitted, 0 rejected`), exit 0 | rejected `Scope` at `x`, exit 1 |
| `E101-SimpRepeatingLawCountedAsPermutation.antt` | E101 (open listed, S) | rejected at `bad` with `RewriteNoOccurrence`; `law` permutes or repeats its variables, exit 1 | accepted, exit 0 |
| `E115-SimpBareWhereFunctionThatTakesArguments.antt` | E115 (open listed, S) | rejected at `bare` with `RewriteNeedsPath`; advice ``give `l` an argument``, exit 1 | accepted, exit 0 |
| `R55-RwListAtSkipsRecursionLeftByFiredClause.antt` | R55 (open listed, S) | rejected at `combined` with `TypeMismatch`; expected type has `take 2 m`, found type has `take 2 l` (later place rewritten instead of recursion), exit 1 | accepted, exit 0 |
| `R57-RwMissesTakeLeftByFiredClause.antt` | R57 (open listed, S) | rejected at `bare` with `TypeMismatch`; expected type has `take 2 m`, found type has `take 2 l` (later place rewritten instead of recursion), exit 1 | accepted, exit 0 |

## Verify

Build the checker from the AnTT workspace root (`antt/`):

```sh
cargo build --release -p antt -p antt-core
```

`antt check` only checks a file as a module of a library, so a standalone
fixture has to be copied into a scratch folder as `Lib.antt`, beside a project
file holding `{"name": "scratch", "src": "."}`. For example, for E145:

```sh
d=$(mktemp -d)
antt_bin="$PWD/target/release/antt"
cp fixtures/soundness-record/E145-ShownBodyElimCaseNamesPrivateConstructor.antt "$d/Lib.antt"
printf '%s\n' '{"name": "scratch", "src": "."}' > "$d/antt-project.json"
(cd "$d" && "$antt_bin" check --no-cache Lib.antt)
```

Or run the script, which makes that scratch folder for each file and checks
the expected exit statuses together with the diagnostic kind/place substrings
listed in the table (its `ok` lines print the substrings it checked):

```sh
sh fixtures/soundness-record/verify.sh
```

After the corresponding rows are fixed, check the expected-after-fix statuses
with:

```sh
sh fixtures/soundness-record/verify.sh --after-fix
```

Set `ANTT=/path/to/antt` to use another binary; otherwise the script looks for
`target/release/antt` under the AnTT root and then on `PATH`.

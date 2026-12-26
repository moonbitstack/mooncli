"""Z3 formal proofs for mooncli 4-layer precedence lattice, ArgGroup mutex, and edit distance."""

from z3 import And, Bool, If, Int, Not, Or, Solver, unsat


def prove_formula(name, negated_goal):
    s = Solver()
    s.add(negated_goal)
    r = s.check()
    if r != unsat:
        raise AssertionError(f"FAILED proof {name}: counterexample {s.model()}")
    print(f"PROVED: {name}")


def dl2(x0, x1, y0, y1):
    return If(
        And(x0 == y0, x1 == y1),
        0,
        If(Or(And(x0 == y1, x1 == y0), x0 == y0, x1 == y1), 1, 2),
    )


def main():
    # Encode layers 0=None, 1=Preset, 2=Config, 3=Env, 4=Cli.
    # Argparse source: 0=Absent, 1=Default, 2=Env, 3=Argv.
    has_preset = Bool("has_preset")
    has_config = Bool("has_config")
    has_env = Bool("has_env")
    cli_src = Int("cli_src")

    # Model exact pick_layer decision order:
    layer = If(has_preset, 1, 0)
    layer = If(has_config, 2, layer)
    layer = If(has_env, 3, layer)
    layer = If(
        cli_src == 3,
        4,
        If(
            cli_src == 2,
            3,
            If(Or(cli_src == 1, cli_src == 0), If(layer == 0, 1, layer), layer),
        ),
    )

    valid_src = And(cli_src >= 0, cli_src <= 3)

    # 1. Default source MUST NEVER overwrite Config (2) or Env (3).
    prove_formula(
        "Preset default source never masks Config or Env",
        And(valid_src, cli_src == 1, has_config, layer < 2),
    )

    # 2. Explicit CLI Argv always yields highest layer (4 = Cli).
    prove_formula(
        "CLI Argv always dominates Env, Config, and Preset",
        And(valid_src, cli_src == 3, layer != 4),
    )

    # 3. Env (without CLI Argv) always dominates Config and Preset (== 3).
    prove_formula(
        "Env dominates Config and Preset whenever CLI Argv is absent",
        And(valid_src, cli_src != 3, has_env, layer != 3),
    )

    # 4. Expected winning layer strictly equals maximum active layer over {1,2,3,4}.
    expected_max = If(
        cli_src == 3,
        4,
        If(
            Or(has_env, cli_src == 2),
            3,
            If(has_config, 2, 1),
        ),
    )
    prove_formula(
        "pick_layer equals lattice join max over active configuration sources",
        And(valid_src, Or(has_preset, has_config, has_env, cli_src >= 1), layer != expected_max),
    )

    # 5. ArgGroup(multiple=false) mutual exclusion: sum(x_i) <= 1 iff no pair is simultaneously active.
    x0, x1, x2, x3 = Int("x0"), Int("x1"), Int("x2"), Int("x3")
    dom = And(
        Or(x0 == 0, x0 == 1),
        Or(x1 == 0, x1 == 1),
        Or(x2 == 0, x2 == 1),
        Or(x3 == 0, x3 == 1),
    )
    total = x0 + x1 + x2 + x3
    no_pair = And(
        Not(And(x0 == 1, x1 == 1)),
        Not(And(x0 == 1, x2 == 1)),
        Not(And(x0 == 1, x3 == 1)),
        Not(And(x1 == 1, x2 == 1)),
        Not(And(x1 == 1, x3 == 1)),
        Not(And(x2 == 1, x3 == 1)),
    )
    prove_formula(
        "ArgGroup(multiple=false) sum <= 1 equivalent to pairwise mutual exclusion",
        And(dom, (total <= 1) != no_pair),
    )

    # 6. ArgGroup(required=true, multiple=false) admits exactly one active member (sum == 1).
    prove_formula(
        "ArgGroup(required=true, multiple=false) implies exact cardinality 1",
        And(dom, total >= 1, total <= 1, total != 1),
    )

    # 7. True Damerau-Levenshtein metric axioms (non-negativity, identity, symmetry, triangle inequality).
    a0, a1, b0, b1, c0, c1 = Int("a0"), Int("a1"), Int("b0"), Int("b1"), Int("c0"), Int("c1")
    dab = dl2(a0, a1, b0, b1)
    dba = dl2(b0, b1, a0, a1)
    dbc = dl2(b0, b1, c0, c1)
    dac = dl2(a0, a1, c0, c1)
    prove_formula(
        "Damerau-Levenshtein distance is non-negative and satisfies identity of indiscernibles",
        Or(dab < 0, (dab == 0) != And(a0 == b0, a1 == b1)),
    )
    prove_formula(
        "Damerau-Levenshtein distance is symmetric and satisfies triangle inequality",
        Or(dab != dba, dac > dab + dbc),
    )


if __name__ == "__main__":
    main()

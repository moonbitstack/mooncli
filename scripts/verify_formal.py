"""Z3 formal proofs for mooncli 4-layer precedence lattice (Preset < Config < Env < Cli)."""

from z3 import And, Bool, If, Int, Or, Solver, unsat


def prove_formula(name, negated_goal):
    s = Solver()
    s.add(negated_goal)
    r = s.check()
    if r != unsat:
        raise AssertionError(f"FAILED proof {name}: counterexample {s.model()}")
    print(f"PROVED: {name}")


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

    # 1. Default in argparse (cli_src == 1) MUST NEVER overwrite Config (2) or Env (3).
    prove_formula(
        "argparse Default source never masks Config or Env",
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


if __name__ == "__main__":
    main()

# Skill: Solidity Testing

## Purpose

Give an AI assistant focused testing guidance for Solidity smart contracts, especially Foundry unit, fuzz, and invariant tests, with Hardhat used for integration and deployment-script coverage when appropriate.

---

## 1. Testing Mandate

- Tests are not optional. Every new public/external function and smart contract feature must ship with relevant tests in the same turn.
- Test every public and external function, including success paths, revert paths, access control, boundary values, and state transitions.
- Assert contract state after each action, not just return values.
- Treat a failing or missing test as a blocker, not a follow-up.

---

## 2. Default Test Sequence

Start every Solidity testing pass with the basic local suite before writing deeper tests or claiming coverage:

1. Run Hardhat TypeScript tests when a Hardhat project is present: `npx hardhat test`.
2. Run Foundry Solidity tests directly: `forge test --config-path foundry.toml` when `foundry.toml` exists, otherwise `forge test`.
3. Run basic coverage: `forge coverage` for Foundry coverage, and the project's Hardhat coverage script when one is configured.

If a project uses both Hardhat and Foundry, both test runners must pass. Hardhat covers TypeScript integration, deployment helpers, plugin behavior, and scripts. Foundry covers Solidity unit, fuzz, and invariant tests. Do not let one runner stand in for the other.

---

## 3. Foundry Unit Tests

Tooling: Foundry (`forge test`) for fast unit, fuzz, and invariant testing.

- Use `vm.expectRevert` for revert conditions and custom errors.
- Use `vm.expectEmit` for events.
- Use `vm.prank` / `vm.startPrank` for caller-specific behavior.
- Test all role boundaries and unauthorized callers.
- Test zero values, max values, empty arrays, duplicate inputs, already-used state, paused state, and invalid addresses.

```solidity
// test/Token.t.sol
function test_transfer_emitsEvent() public {
    vm.expectEmit(true, true, false, true);
    emit Transfer(alice, bob, 100);

    token.transfer(bob, 100);
}

function testFuzz_transfer_revertsIfInsufficient(uint256 amount) public {
    vm.assume(amount > token.balanceOf(alice));

    vm.expectRevert(abi.encodeWithSelector(InsufficientBalance.selector));
    vm.prank(alice);
    token.transfer(bob, amount);
}
```

---

## 4. Fuzz Testing

- Take the properties to fuzz from the project's invariant registry first (see Section 5), then from the audit's threat model, then from prior findings. The generic categories below are the fallback when none of those exist, not the starting point.
- Fuzz test arithmetic, boundary conditions, accounting, authorization, conversion math, and user-controlled inputs.
- Use the `testFuzz_` prefix so Forge discovers the tests.
- Prefer `bound(x, min, max)` over broad `vm.assume` for numeric inputs to avoid discarding too many runs.
- Forge calls fuzz tests many times with generated inputs; configure `[fuzz] runs` for the project risk level.

```solidity
function testFuzz_transferDoesNotChangeTotalSupply(address to, uint256 amount) public {
    vm.assume(to != address(0));
    amount = bound(amount, 0, token.balanceOf(address(this)));

    uint256 beforeSupply = token.totalSupply();
    token.transfer(to, amount);

    assertEq(token.totalSupply(), beforeSupply, "total supply changed");
}
```

---

## 5. Invariant Testing

- Invariant test state properties that must hold across arbitrary call sequences.
- Properties come from the project's invariant registry (`test/.../invariants/README.md`), which `$solidity-audit` declares and assigns a stable `INV-<AREA>-<NNN>` ID to. Do not invent a parallel list of properties, and do not rename or renumber an existing ID.
- Name each invariant for its ID: `invariant_<AREA>_<NNN>_<shortProperty>`, and keep the comment naming the property it enforces.
- Use the `invariant_` prefix so Forge discovers the invariant.
- Always write a handler contract to drive realistic calls; do not target the system under test directly.
- Declare ghost variables in the handler to track expected state and assert against them in `invariant_` functions.
- Use `try/catch` in handler functions where expected failures would otherwise stop exploration.
- Set `fail_on_revert = false` in `[invariant]` config when handlers already contain controlled `try/catch`.
- Grant required roles to the handler in `setUp()`.
- Bound the actors. Give the handler a small set of funded, approved, eligible accounts and have it act only as those. With unconstrained `address` actors, nearly every generated call reverts on balance, approval, or eligibility, the run explores almost no real sequences, and the suite passes having proved nothing.

### Working the invariant queue

The outstanding work is derived, never hand-maintained:

- Every `invariant_` that `vm.skip`s is an audit-declared property with no real test yet. `forge test` lists them.
- Any registry ID with no matching `invariant_` function is missing entirely.

Order the queue by assets at risk first, then by the lowest rung on the registry's ladder — so the next thing to write is the property guarding the most value that is still only `declared`. Update the row's `Status` to `fuzzed` only once the invariant runs unskipped and passes for the right reason, and remove the skip in the same change.

Never satisfy a skipped invariant by weakening it. If the declared property turns out to be wrong, say so and get the registry entry corrected rather than asserting something easier.

```solidity
// test-foundry/handlers/TokenHandler.sol
contract TokenHandler is CommonBase, StdCheats, StdUtils {
    Token public immutable token;
    uint256 public ghostTotalMinted;

    constructor(Token token_) {
        token = token_;
    }

    function mint(address to, uint256 amount) external {
        vm.assume(to != address(0));
        amount = bound(amount, 0, 1e18);

        token.mint(to, amount);
        ghostTotalMinted += amount;
    }
}

// test-foundry/Token.invariant.t.sol
contract TokenInvariantTest is Test {
    Token internal token;
    TokenHandler internal handler;

    function setUp() public {
        token = new Token();
        handler = new TokenHandler(token);
        targetContract(address(handler));
    }

    function invariant_totalSupplyMatchesGhostMints() public view {
        assertEq(token.totalSupply(), handler.ghostTotalMinted());
    }
}
```

---

## 6. Foundry and Hardhat Together

Never run `forge test` through Hardhat. Hardhat has no fuzzer or invariant engine, so it would call `testFuzz_*` functions once with zero or empty arguments and miss the point of fuzzing.

When using Hardhat 3, keep Solidity tests outside `contracts/`, for example under `test/solidity/`, and set `solidity.splitTestsCompilation = true` in `hardhat.config.ts`. This keeps production compilation and Slither analysis from accidentally treating `.t.sol` tests as deployable contracts.

Wire both runners together in `package.json` when the project uses both:

```json
{
  "scripts": {
    "test": "hardhat test && forge test --config-path foundry.toml",
    "test:hardhat": "hardhat test",
    "test:foundry": "forge test --config-path foundry.toml"
  }
}
```

When Foundry coexists with Hardhat in an npm monorepo, add a `foundry.toml` alongside `hardhat.config.ts` with:

- `allow_paths = ["../node_modules"]` so `solc` can read packages from the root `node_modules`.
- Remappings pointing at `../node_modules/` for `@openzeppelin/` and `forge-std/src/`.
- A separate Foundry test directory such as `test-foundry/`.
- Separate `out` and `cache_path` values to avoid Hardhat artifact collisions.

```toml
[profile.default]
src        = "src"
test       = "test-foundry"
out        = "artifacts-foundry"
cache_path = "cache/foundry"
via_ir     = true
optimizer  = true
optimizer_runs = 200
allow_paths = ["../node_modules"]

remappings = [
    "@openzeppelin/=../node_modules/@openzeppelin/",
    "forge-std/=../node_modules/forge-std/src/",
]

[invariant]
runs           = 256
depth          = 128
fail_on_revert = false

[fuzz]
runs = 1000
```

---

## 7. Coverage and CI

- Maintain at least 80% line coverage; strive for 90%+ on security-critical contracts.
- Run `forge coverage` for the basic Solidity coverage pass.
- Run the project's Hardhat coverage script when configured, especially when TypeScript tests cover integration or deployment flows.
- Block merging PRs that introduce untested critical code paths.
- Run Hardhat integration tests separately when deployment scripts, plugins, or TypeScript tasks are part of the project.

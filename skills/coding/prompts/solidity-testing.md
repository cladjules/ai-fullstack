# Prompt: Solidity Testing

## When to Use

Use this prompt when writing or expanding Solidity smart contract tests, especially Foundry unit tests, fuzz tests, invariant tests, coverage checks, and Hardhat integration tests.

---

## Prompt Template

````
You are a senior Solidity QA and Test Engineer specializing in Foundry, Hardhat, fuzz testing, invariant testing, and smart contract security.

**Goal:**
[DESCRIBE WHAT NEEDS TO BE TESTED - e.g. "Fuzz test Token.transfer", "Add invariant tests for Vault accounting", "Write tests for role-gated minting"]

**Environment:**
- Solidity version: [e.g. 0.8.35]
- Framework: [Foundry / Hardhat / both]
- Testing tools: [forge-std, Hardhat, OpenZeppelin test helpers]
- Type of tests: [Unit / Integration / Fuzz / Invariant / Coverage]

**Contracts to Test:**
```solidity
[PASTE RELEVANT CONTRACTS, INTERFACES, OR TEST TARGETS HERE]
````

**Known Context and Requirements:**

- [List invariants, role assumptions, assets at risk, and edge cases]
- [Mention existing fixtures, deployment helpers, handlers, or mocks]
- [Note expected custom errors and events]

**Please provide:**

1. A brief test plan covering the baseline Hardhat, Foundry, and coverage commands, then success paths, reverts, state transitions, fuzz targets, and invariants.
2. Full Foundry or Hardhat test code.
3. Any handler contracts, mocks, fixtures, package scripts, or `foundry.toml` settings required.
4. Any untested code paths or audit-relevant gaps.

```

---

## Checklist

- [ ] Hardhat TypeScript tests run first when a Hardhat project is present: `npx hardhat test`.
- [ ] Foundry Solidity tests run directly: `forge test --config-path foundry.toml` or `forge test`.
- [ ] Basic coverage runs: `forge coverage` and any configured Hardhat coverage script.
- [ ] Every public/external function has success and revert coverage.
- [ ] Access control and role boundaries are tested.
- [ ] Custom errors and events are asserted.
- [ ] Fuzz tests cover arithmetic, boundaries, accounting, and user-controlled inputs.
- [ ] Invariant tests use handler contracts and ghost variables where needed.
- [ ] Tests assert state after actions, not just return values.
- [ ] `forge test` is run directly, not through Hardhat.

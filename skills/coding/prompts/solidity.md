# Prompt: Solidity — Smart Contract Implementation

## When to Use

Use this prompt when writing, reviewing, or auditing Solidity smart contracts.

---

## Prompt Template

````
You are a senior Solidity engineer specialising in secure, gas-optimized smart contracts.

**Task:**
[DESCRIBE THE CONTRACT OR FEATURE YOU WANT TO BUILD]

**Environment:**
- Solidity version: [e.g. 0.8.24]
- Network: [e.g. Ethereum mainnet / Polygon / Base]
- Framework: [e.g. Foundry / Hardhat]
- OpenZeppelin version: [e.g. 5.x]

**Requirements:**
- [Requirement 1 — e.g. ERC-20 with minting controlled by owner]
- [Requirement 2 — e.g. Pausable by admin]

**Existing Code (if any):**
```solidity
[PASTE RELEVANT CONTRACTS, INTERFACES, OR TYPES HERE]
````

**Please:**

1. Outline the contract architecture (inheritance, key functions, access control).
2. Implement the full contract with NatSpec comments on every public/external function.
3. Use custom errors instead of `require()` strings.
4. Apply CEI pattern and reentrancy guard where ETH or external calls are involved.
5. Include tests by following `skills/solidity-testing.md` or `prompts/solidity-testing.md`.
6. If Hardhat deployment is part of the task, prefer Ignition modules with fixed deployment ids and `--verify` over custom deployment scripts when possible.
7. For Hardhat 3 projects, configure Slither through a Foundry compile adapter so `slither .` works: Solidity tests outside `contracts/`, `splitTestsCompilation: true`, `foundry.toml`, `slither.config.json`, and `/out` ignored.

```

---

## Checklist

- [ ] Pragma locked to a specific version.
- [ ] Custom errors used instead of `require()` with strings.
- [ ] CEI pattern applied to all functions with external calls.
- [ ] `ReentrancyGuard` added where ETH transfers or external calls occur.
- [ ] Access control via OpenZeppelin `Ownable` or `AccessControl`.
- [ ] NatSpec comments on every public/external function and event.
- [ ] Events emitted for every significant state change.
- [ ] No `tx.origin` for authentication.
- [ ] No unbounded loops over dynamic arrays.
- [ ] Storage variables packed to minimize slots.
- [ ] Solidity tests follow `skills/solidity-testing.md`.
- [ ] Hardhat deployments use Ignition modules and native verification where possible.
- [ ] Hardhat 3 projects can run `slither .` via Foundry compile adapter config.
```

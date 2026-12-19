# Prompt: Smart Contract Audit

## When to Use

Use this prompt when you want to run a full multi-model security audit on one or more Solidity contracts.
Copy the template below, fill in the placeholders, and send it to the Solidity Audit Agent.

---

## Prompt Template

```
@agent solidity-audit

Audit the following Solidity contract(s) for security vulnerabilities.

## Contracts in Scope

[LIST FILE NAMES OR PASTE CODE DIRECTLY]

## Solidity Version

[e.g. 0.8.29]

## External Dependencies

[e.g. OpenZeppelin 5.x, Uniswap V3, Chainlink Price Feeds — or "none"]

## Chain / Deployment Context

[e.g. Ethereum mainnet pre-deploy, Base deployed contract, Arbitrum upgrade diff, local prototype]

## Context / Purpose of the Contract

[Briefly describe what the contract does — e.g. "ERC-20 token with vesting", "NFT minting contract with allowlist", "Yield vault that integrates Aave"]

## Assets at Risk

[e.g. ETH deposits, USDC principal, vault shares, reward tokens, governance voting power]

## Trusted Roles / Admin Assumptions

[e.g. Owner is a 3-of-5 Gnosis Safe, keeper is trusted only for liveness, proxy admin behind a 48h timelock]

## Known Constraints or Accepted Risks

[Any intentional design decisions the auditors should be aware of — e.g. "upgradeability is intentional", "owner is a multi-sig"]

## Tooling Outputs

[Paste existing `forge test`, `slither`, `hardhat test`, coverage, or storage-layout output if already available. Otherwise say "check local tools first, then run available tools".]

## Audit Depth

[ ] Quick pass — Critical and High only
[x] Standard — All severities
[ ] Deep dive — All severities + gas optimisation report
```

---

## What the Agent Will Do

1. Read all contracts in scope.
2. Build a threat model covering assets, roles, attacker capabilities, assumptions, and invariants.
3. Check that required audit tools are installed locally, record versions/paths, and stop before the full audit if required tools are missing.
4. Run available tooling or review pasted outputs (`forge test`, `slither`, coverage, storage layout, Hardhat tests).
   - For Hardhat 3, make `slither .` work via a Foundry compile adapter (`foundry.toml` + `slither.config.json`) instead of relying on Slither's Hardhat backend.
5. Use sub-agents when available to run three sub-auditors in parallel, each on a different agent or model when more than one is installed (for example Opus 5.5, Sonnet 5.5, and Fable 5.1 when only Claude is available). Each sub-auditor runs the full checklist independently, then applies extra depth to a primary focus area:
   - **Alpha** — full checklist + deeper logic, reentrancy, arithmetic, access control, external calls
   - **Beta** — full checklist + deeper proxy, upgradeability, token standards, gas, storage, compiler issues
   - **Gamma** — full checklist + deeper DeFi, MEV, signatures, randomness, DoS
6. If sub-agents are unavailable, emulate the same three full-checklist passes sequentially and mark the report as fallback mode.
7. Compare disagreements, validate, deduplicate, and merge all findings.
8. Produce a full severity-graded audit report with rejected false positives and checklist coverage.
9. Ask you what to do: fix issues, export the report, or re-audit.

---

## Severity Reference

| Level            | Meaning                                        |
| ---------------- | ---------------------------------------------- |
| 🔴 Critical      | Direct loss of funds or complete access bypass |
| 🟠 High          | Likely exploit, significant impact             |
| 🟡 Medium        | Possible exploit under specific conditions     |
| 🔵 Low           | Minor risk or best-practice violation          |
| ⚪ Informational | Code quality, style, gas micro-opts            |

---

## Example Usage

```
@agent solidity-audit

Audit the following Solidity contract.

## Contracts in Scope

contracts/StakingVault.sol
contracts/RewardToken.sol

## Solidity Version
0.8.29

## External Dependencies
OpenZeppelin 5.2, Chainlink AggregatorV3Interface

## Chain / Deployment Context
Ethereum mainnet pre-deploy

## Context
A yield-bearing staking vault. Users deposit ERC-20 tokens, earn rewards over time,
and can withdraw at any point. Rewards are calculated using a Chainlink price feed.

## Assets at Risk
Staked ERC-20 principal, reward tokens, vault accounting shares

## Trusted Roles / Admin Assumptions
Owner is a 3-of-5 Gnosis Safe. Keeper can trigger reward updates but must not control accounting.

## Known Constraints
Owner is a 3-of-5 Gnosis Safe. Upgradeability is not used.

## Tooling Outputs
check local tools first, then run available tools

## Audit Depth
[x] Standard — All severities
```

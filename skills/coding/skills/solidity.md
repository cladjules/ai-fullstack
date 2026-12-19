# Skill: Solidity & Smart Contracts

## Purpose

Give an AI assistant deep knowledge of secure, gas-optimized Solidity development using modern patterns and industry-standard libraries.

---

## 1. Language & Compiler

- Always use the **latest stable Solidity version**. Check with `npm show solc version` or query https://binaries.soliditylang.org/macosx-amd64/list.json. Update both `pragma solidity ^x.y.z;` in every `.sol` file **and** the `version` field in `hardhat.config.ts`.
- Lock the pragma to a specific minor version in production contracts (e.g. `pragma solidity 0.8.35;`).
- Enable the optimizer with an appropriate runs value (e.g. `200` for general use, higher for frequently called contracts).

## 1a. Project Scaffolding

- Always initialize new Hardhat projects with `npx hardhat --init` and accept all defaults (press Enter / say yes to everything).

---

## 2. Security Patterns

- **CEI (Checks-Effects-Interactions)** — always update state _before_ making external calls to prevent reentrancy.
- **Reentrancy guard** — use `ReentrancyGuard` from OpenZeppelin on any function that transfers ETH or calls external contracts.
- **Access control** — use `Ownable` or `AccessControl` from OpenZeppelin; never roll your own.
- **Input validation** — validate all parameters at the top of every function using `require` or custom errors.
- **Integer safety** — prefer `SafeMath` patterns (built-in post-0.8) and be explicit about casting between types.
- **Avoid `tx.origin`** — use `msg.sender` for authentication.
- **Pull-over-push payments** — prefer withdrawal patterns over directly pushing ETH to prevent DOS attacks.

---

## 3. Gas Optimization

- Use `custom errors` instead of `require()` with strings — they are cheaper to deploy and revert.

```solidity
// Bad
require(balance >= amount, "Insufficient balance");

// Good
error InsufficientBalance(uint256 available, uint256 required);
if (balance < amount) revert InsufficientBalance(balance, amount);
```

- Pack storage variables — order struct fields from largest to smallest type to minimize storage slots.
- Mark functions `view` or `pure` when they do not modify state.
- Use `immutable` for values set once in the constructor; use `constant` for compile-time values.
- Prefer `calldata` over `memory` for function parameters that are not mutated.
- Cache storage reads in local variables inside loops (`uint256 len = array.length`).
- Avoid unbounded loops over dynamic arrays — cap iteration or use off-chain computation.

---

## 4. Code Quality & Documentation

- Use **NatSpec** comments on every public/external function and event.

```solidity
/// @notice Transfers tokens to a recipient.
/// @param to The recipient address.
/// @param amount The number of tokens to transfer.
/// @return success True if the transfer succeeded.
function transfer(address to, uint256 amount) external returns (bool success);
```

- Emit events for every significant state change to support off-chain indexing.
- Group related state variables, events, errors, and functions together for readability.

---

## 5. OpenZeppelin Standards

Leverage OpenZeppelin contracts instead of custom implementations for:

- ERC-20, ERC-721, ERC-1155 token standards
- `Ownable`, `AccessControl`, `AccessControlEnumerable`
- `ReentrancyGuard`, `Pausable`
- `SafeERC20` for token transfers
- Upgradeable variants (`@openzeppelin/contracts-upgradeable`) when proxy patterns are needed

---

## 6. Auditing

- Before deployment, run **Slither** static analysis and review findings.
- For Hardhat 3 projects, do not rely on Slither's Hardhat backend. Configure Slither to use Foundry as a compile adapter so the command stays `slither .`:
  - Keep production contracts under `contracts/`.
  - Keep Solidity tests outside `contracts/`, for example `test/solidity/`.
  - Set `solidity.splitTestsCompilation = true` in `hardhat.config.ts`.
  - Add a minimal `foundry.toml` with matching `solc`, optimizer, `via_ir`, `evm_version`, remappings, `src = "contracts"`, `test = "test/solidity"`, `libs = ["node_modules"]`, and `out = "out"`.
  - Add `slither.config.json` with `"compile_force_framework": "foundry"`, `"exclude_dependencies": true`, `"fail_on": "none"`, and a path filter for `node_modules`, tests, and mocks.
  - Add `/out` to `.gitignore`.
  - Then run `slither .`; Foundry is only producing build metadata for Slither, while Hardhat can remain the test/deploy toolchain. Do not install npm `solc`/`solcjs` for this purpose.
- Document known risks and out-of-scope issues for auditors.
- For Solidity testing guidance, load [solidity-testing.md](solidity-testing.md).

---

## 7. Tooling & CI

- Install and configure `husky`, `eslint`, and `prettier` for every Solidity project, especially when using Hardhat, Foundry scripts, or TypeScript-based tooling.
- Configure `husky` pre-commit hooks to run `npm run lint` and `npm run pretty` in every Solidity project.
- If the repository includes any `.ts` or `.tsx` files, also require `npm run type-check` in the same `husky` hook.
- Ensure `package.json` exposes `lint`, `pretty`, and, when TypeScript is present, `type-check` scripts so developers and CI use the same entry points.
- Scope prettier scripts to `**/*.{ts,js,sol}` — never run prettier on JSON, Markdown, or other file types. Example: `"pretty": "prettier --check \"**/*.{ts,js,sol}\""`, `"pretty:fix": "prettier --write \"**/*.{ts,js,sol}\""}`.
- Add a GitHub Actions workflow named `PR checks` that runs on `pull_request` for every branch and executes `npm i`, `npm run lint`, `npm run pretty`, and `npm run type-check` when TypeScript exists in the repo.

---

## 8. Deployment & Upgrades

- Use deployment modules first: for Hardhat, prefer Ignition modules with fixed deployment ids and `--verify`; for Foundry, use `script/`. Only add custom Hardhat deployment scripts when Ignition cannot model the operation.
- Store constructor arguments and deployment addresses in Ignition parameters/deployment artifacts or an explicit manifest file.
- For upgradeable contracts, use the **Transparent Proxy** or **UUPS** pattern from OpenZeppelin; document the upgrade authority clearly.
- Verify contracts through native framework verification flags/tasks, such as Ignition `--verify`, immediately after deployment.

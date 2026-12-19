---
name: solidity-audit
description: Audit Solidity smart contracts through threat modeling, invariant analysis, tooling, adversarial review, and actionable findings. Use for authorized smart-contract security reviews; do not use for ordinary Solidity implementation alone.
---

# Solidity Audit

Read the project's stack profile (`docs/stack.md`) before choosing tools. When it is missing or does not cover this area, run `project-setup` for that area rather than guessing.

## Purpose

Give an AI assistant deep knowledge of smart contract security auditing, enabling it to coordinate three independent review passes across distinct attack surfaces and synthesise their findings into a structured, actionable report.

## 1. Audit Scope & Setup

- Before starting, read every `.sol` file in scope. Also read inherited contracts, interfaces, mocks, libraries, `hardhat.config.ts`, `foundry.toml`, `remappings.txt`, `package.json`, lockfiles, and deployment scripts.
- Inspect the surrounding project layout where present: `src/`, `contracts/`, `lib/`, `test/`, `script/`, `deploy/`, deployment artifacts, `.env.example`, generated ABIs, and external protocol interfaces.
- Note the Solidity compiler version, optimizer settings, EVM target, OpenZeppelin version, dependency versions, chain targets, and all external protocol integrations (Uniswap, Chainlink, Aave, LayerZero, EigenLayer, etc.).
- Identify whether the audit is for deployed code, pre-deploy code, an upgrade, a fork, or a diff. For upgrades, compare storage layout and initialization paths against the previous implementation.
- If the user has not specified which files to audit, ask before proceeding.

## 1a. Threat Model & Invariants

Before assigning findings, define the protocol context:

- Assets at risk — native ETH, ERC-20 balances, NFTs, shares, rewards, debt, governance power, oracle authority, upgrade authority.
- Trusted roles — owner, admin, pauser, keeper, relayer, oracle updater, bridge endpoint, proxy admin, multisig, timelock.
- Attacker capabilities — arbitrary external account, malicious token, malicious receiver hook, validator/miner/sequencer influence, flash-loan capital, MEV ordering, compromised low-privilege role.
- External assumptions — oracle freshness, bridge finality, sequencer uptime, DEX liquidity, ERC standard compliance, off-chain signer correctness.
- Core invariants — conservation of assets, shares-to-assets consistency, no unauthorized mint/burn/withdraw, debt solvency, reward accounting monotonicity, one-time initialization, role boundaries, emergency controls.
- Accepted risks and centralization assumptions — explicitly separate user-accepted trust assumptions from vulnerabilities.

Every sub-auditor must reason from these invariants, not only from checklist matching.

### Give every invariant a stable ID

Each core invariant gets an ID of the form `INV-<AREA>-<NNN>` (`INV-VAULT-001`, `INV-TOKEN-003`) at the moment it is declared. The ID is the join key between the audit, the tests, and later findings, so:

- IDs are append-only. Never reuse or renumber one.
- A superseded invariant is marked `superseded (YYYY-MM-DD)` with its replacement ID, never deleted.
- Every finding cites the ID it breaks (Section 5).

### Emit the invariants as test stubs

Declaring an invariant in prose only is not enough; a prose list drifts from the contracts within one release. Write the declared invariants into the project's invariant test file (`test/.../invariants/<Area>Invariants.t.sol` or the project's equivalent) as one `invariant_` function per ID, named `invariant_<AREA>_<NNN>_<shortProperty>`:

```solidity
/// INV-VAULT-001: total shares never exceed the assets the vault holds.
function invariant_VAULT_001_sharesNeverExceedAssets() public {
    vm.skip(true); // TODO: needs a handler with funded, approved, eligible actors.
}
```

Stub only. Write the declaration, the comment naming the property, and `vm.skip(true)` with the reason it cannot run yet. Do not write handlers, ghost variables, or the real assertion — `$solidity-testing` owns that. Do not touch the contracts under audit or implement any fix.

A skipped invariant is visible in `forge test` output and countable. That skip list is the work queue.

### Maintain the invariant registry

Keep one committed table beside the invariant tests (`test/.../invariants/README.md` or the project's equivalent), one row per ID:

| ID | Invariant | Status | Source | Findings |
| --- | --- | --- | --- | --- |
| INV-VAULT-001 | Total shares never exceed the assets the vault holds | declared | audit 2026-12 | — |

`Status` is the maturity ladder for that property: `declared` (stub only) -> `fuzzed` (a passing invariant test drives it) -> `proved` (a symbolic or formal check covers it) -> `alarmed` (also checked in production, per `$monitoring`). Report the current status distribution in the audit summary.

## 1b. Required Tooling Pass

Before running the audit, always check that audit tools are installed locally and record the result. Do not assume a tool exists because the project has config files.

Run a local preflight appropriate to the repo, for example:

- `command -v forge && forge --version`
- `command -v cast && cast --version`
- `command -v anvil && anvil --version`
- `command -v slither && slither --version`
- `command -v solhint && solhint --version`
- `command -v node && node --version`
- `command -v npm && npm --version`
- `command -v pnpm && pnpm --version` when `pnpm-lock.yaml` exists
- `command -v yarn && yarn --version` when `yarn.lock` exists
- `npx hardhat --version` when a Hardhat project is present

If a required tool for the requested audit depth is missing locally, stop before the full audit and ask the user to install it or provide saved outputs. If an optional tool is missing, continue only after documenting the coverage limitation in the tooling results.

When the repository supports these tools and the local preflight passes, run them or review user-provided outputs:

- `forge test` and, when meaningful, `forge test -vvv`
- `forge coverage` for coverage gaps around security-critical code
- `forge inspect <Contract> storage-layout` or the project's equivalent storage layout command for upgradeable contracts
- `slither .` for static analysis
- `solhint` / `solhint "**/*.sol"` when configured
- `npx hardhat test` for Hardhat projects
- `npm audit`, `pnpm audit`, `yarn npm audit`, or the ecosystem-equivalent dependency review when a JavaScript package manager is present

For Hardhat 3 projects, Slither's Hardhat/crytic-compile backend may fail on Hardhat 3 build-info. Prefer making the literal command `slither .` work by using Foundry only as Slither's compile adapter:

1. Keep production contracts in `contracts/`; move Solidity tests to `test/solidity/` or another non-`contracts/` test directory.
2. Set `solidity.splitTestsCompilation = true` in `hardhat.config.ts`.
3. Add `/out` to `.gitignore`.
4. Add a minimal `foundry.toml` that mirrors the Hardhat compiler settings:

```toml
[profile.default]
src = "contracts"
test = "test/solidity"
script = "scripts"
out = "out"
libs = ["node_modules"]
solc = "0.8.28"
evm_version = "cancun"
optimizer = true
optimizer_runs = 200
via_ir = true
remappings = [
  "@openzeppelin/=node_modules/@openzeppelin/",
  "@chainlink/=node_modules/@chainlink/",
  "forge-std/=node_modules/forge-std/src/"
]
```

5. Add `slither.config.json`:

```json
{
  "compile_force_framework": "foundry",
  "exclude_dependencies": true,
  "fail_on": "none",
  "filter_paths": "(node_modules/|test/|contracts/test/)"
}
```

Then run `slither .`. Foundry is only producing build metadata for Slither; Hardhat can remain the project compile/test/deploy/Ignition toolchain. Do not install npm `solc`/`solcjs` for this purpose; Slither needs native `solc` when using direct solc mode, and the Foundry adapter avoids that long direct-solc command.

Do not treat tool output as authoritative. Triage each warning against reachable code paths and include useful false-positive notes in the final report.

## 2. Master Vulnerability Checklist

Every audit MUST check all of the following. Each sub-auditor must run the full checklist independently, then apply extra depth to its assigned focus area (see Section 3). The lead auditor is responsible for comparing results, resolving disagreements, and ensuring full coverage.

### 2a. Reentrancy

- [ ] Single-function reentrancy — external call before state update (CEI violation)
- [ ] Cross-function reentrancy — two functions sharing state, one callable during the other's execution
- [ ] Cross-contract reentrancy — attacker re-enters via a third contract
- [ ] Read-only reentrancy — view function returns stale state during a reentrant call (affects dependent protocols)
- [ ] ERC-777 / callback reentrancy — `tokensToSend` / `tokensReceived` hooks exploited
- [ ] Nested callback exposure — per-call flash-loan or mint caps ignore aggregate outstanding principal or supply; enforce non-reentrancy or account for total exposure before callbacks

### 2b. Integer & Arithmetic

- [ ] Integer overflow (pre-0.8 unchecked arithmetic or explicit `unchecked {}` blocks)
- [ ] Integer underflow (same)
- [ ] Precision loss / rounding errors — multiply before dividing where safe, then check reordered intermediate expressions for overflow
- [ ] Narrowing casts — range-check the full-width value, especially after arithmetic, or use checked casts; Solidity 0.8+ does not revert on truncation
- [ ] Phantom overflow in intermediate calculations (result fits but intermediate does not)
- [ ] Dust and minimum-amount rounding — nonzero mint, borrow, or fee-bearing actions must not round their charge to zero; use protocol-favourable rounding or an explicit minimum fee
- [ ] Ambiguous zero sentinel — reject zero collateral values, undefined ratios, or other invalid calculations and require every caller to handle them consistently so solvency checks fail closed
- [ ] Asymmetric rounding or aggregation — enforce conservation across gross value, user credit, fees or commission, refunds, and explicitly tracked remainders
- [ ] Remainder recipient eligibility — skipped or rejected final recipients must not strand rounding dust; distributed, refunded, and retained amounts must reconcile to input

### 2c. Access Control

- [ ] Missing `onlyOwner` / role checks on privileged functions
- [ ] Incorrect modifier ordering or missing modifiers
- [ ] `tx.origin` used for authentication (phishable)
- [ ] Privilege escalation — unprivileged caller can reach admin function via intermediary
- [ ] Unprotected initializer in upgradeable contracts (missing `initializer` modifier)
- [ ] Self-destruct callable by non-owner
- [ ] Ownership renounced without a two-step transfer pattern
- [ ] Factory contracts deploying privileged children without restricting creation or downstream trust — factory origin must not imply authorization when callers control child ownership or supply
- [ ] Pause state not enforced across every asset-exit path and its final authorization hook or callback
- [ ] Internal cleanup calls a public function with stricter, caller-dependent authorization than the outer operation; use an internal primitive without a second permission check
- [ ] Caller can reserve or mutate per-user state without proving authority for the referenced identity; singleton request keys omit the owner or requester, or invalid requests can occupy or renew liveness-critical slots
- [ ] Revoked authorization can reactivate after role regrant or user opt-out; test grant, revoke, opt-out, and regrant as one lifecycle
- [ ] Privileged execution trusts cached or off-chain authorization data; re-read authoritative on-chain state immediately before execution and bind the verified address into calldata

### 2d. Logic & Business Logic

- [ ] Incorrect state machine transitions — enforce strict lifecycle guards, monotonic states, one-time initialization, and invalidation of cancelled or expired pre-activation records
- [ ] Off-by-one errors in loop bounds, index access, and lifecycle windows — test equality at the first period after exit and derive eligibility and denominators from the same historical state
- [ ] Wrong operator (`<` vs `<=`, `&&` vs `||`) — test security thresholds at `value - 1`, `value`, and `value + 1`
- [ ] Missing zero / null address checks (`address(0)` guard)
- [ ] Incorrect handling of return values from external calls
- [ ] Unchecked low-level call return value (`call`, `delegatecall`, `staticcall`)
- [ ] Silent failure — function returns `false` instead of reverting, caller ignores it
- [ ] Stale storage read in multi-step calculation — function computes a fresh intermediate value but then reads the old version from storage instead of using the local variable in subsequent steps
- [ ] Asymmetric global accumulator — every balance-changing path, including fees, rewards, penalties, migrations, and administrative adjustments, updates all solvency, delegation, voting, and reward aggregates atomically
- [ ] Enumerable mapping index infers membership from a mutable balance — track membership explicitly and reject duplicate identifiers, including through zero-amount operations
- [ ] State flag lifecycle mismatch — inspect reversal, cleanup, terminal, replay, and later-funding paths so flags are cleared, preserved, or reopened consistently
- [ ] Reward accrual frequency not limited — an external function (e.g., `poke()`, `kick()`) triggers reward accrual on every call with no modifier or cooldown, enabling multi-call inflation
- [ ] Non-deterministic binary search on historical state — when timestamps are duplicated, a naive binary search returns inconsistent results; implementations must be explicitly left-biased or right-biased
- [ ] Creation-only invariant — composition, merge, split, migration, and internal-update paths must validate derived state after records are combined
- [ ] Replayable multi-step work — clear consumed inputs or mark each process, epoch, or batch permanently processed across restart paths
- [ ] Voting-power lifecycle mismatch — mint, burn, delegation, withdrawal, reassignment, penalties, and migration must synchronize or invalidate existing votes and checkpoints
- [ ] Cached accounting divergence — reconcile every inflow and outflow, including protocol fees, against authoritative external balances, actual token deltas, and every aggregate used for liquidity or solvency
- [ ] Missing liabilities or reservations — surplus and capacity calculations include pending withdrawals, queued redemptions, vesting claims, reserved fees, cross-period obligations, and other uncustodied or reversible claims
- [ ] Unbacked position accounting — collateral or balance increases require an actual transfer from the provider; pooled balances and allowances are not loan-specific escrow
- [ ] Gross/net amount mismatch — use canonical values consistently across identifiers, storage, limits, settlement, and fee or conversion validation
- [ ] Fee-bearing withdrawal permits `netAmount == 0`; test equality at fee caps and require a positive net result
- [ ] Balance-based cap queries the wrong asset or relies on a coupling assumption that breaks at maturity, expiry, or another lifecycle transition
- [ ] Derived security limit is computed but not enforced, combined with the wrong `min`/`max`, or omitted from a downstream path
- [ ] Configuration semantics mismatch — names, units, comments, setters, formulas, and monotonic effects disagree, especially for divisors
- [ ] Irreversible or permanent configuration omits uniqueness, ordering, nonzero, or sensible-bound checks against existing records
- [ ] Historical accrual falls back to mutable current configuration; checkpoint rates and other time-dependent parameters at period boundaries and define which checkpoint applies exactly at an update timestamp
- [ ] Multi-transaction distribution uses mutable ownership or balances instead of an immutable entitlement snapshot; test transfers, mints, burns, and purchases at batch boundaries
- [ ] Identifier normalization is inconsistent across hashing, ownership, resolver discovery, records, or display; canonicalize once at the trust boundary and treat nested resolver calldata as adversarial
- [ ] External-call recipient confusion — routers and intermediaries use `msg.sender` instead of an explicit ultimate beneficiary for residual or returned assets
- [ ] Phased migration permits zero or multiple active mechanisms; keep the old path live until the replacement is operational and enforce exactly one valid mechanism

### 2e. External Calls & Interactions

- [ ] Reentrancy from external calls (covered above, but also check pull-payment patterns)
- [ ] Unchecked `transfer()` / `send()` — both forward only 2300 gas and silently fail
- [ ] Unsafe use of low-level `call{value: ...}()` without success check
- [ ] Delegatecall to untrusted or user-supplied address
- [ ] Callback / hook abuse (ERC-721 `onERC721Received`, ERC-1155 `onERC1155Received`)
- [ ] Return-bomb attack — untrusted calls copy unbounded return data; bound assembly copying or discard unused data
- [ ] `payable` function with early-return path — if execution returns before the primary external call, `msg.value` is silently trapped in the contract with no refund path
- [ ] Bridge / cross-chain callback failure after assets cross domains — isolate downstream reverts and record claimable funds or provide a secure recovery path
- [ ] Authorization or validation hook receives incomplete call data — forward the exact original bytes and test decoding of every argument, not only the selector
- [ ] External withdrawal or redemption assumes the requested amount arrived — reconcile authoritative balances and actual token deltas
- [ ] Partial-fill integration treats success or nonzero output as full consumption — measure input deltas and require a full fill or refund leftovers to the original payer
- [ ] Best-effort native refund ignores failure — record ownership of retained funds, prevent unrelated callers from consuming shared-router balances, and provide pull-based recovery
- [ ] Executor consumes a queued operation despite failed target execution — check call success, revert consumption on failure, and account for EIP-150 gas forwarding

### 2f. Flash Loan & DeFi-Specific

- [ ] Flash-loan price manipulation — spot price read in same transaction as action
- [ ] Oracle manipulation — single-source price feeds, no staleness check, no circuit breaker
- [ ] Chainlink round validation — require `answer > 0`, `updatedAt != 0`, `answeredInRound >= roundId`, and a freshness bound appropriate to asset volatility, feed heartbeat, execution delays, cooldowns, and permitted deviation
- [ ] Uniswap V2/V3 spot price used as oracle (TWAP required)
- [ ] Oracle history assumes contiguous or monotonic round identifiers — prove the TWAP spans the required interval and fail safely without enough valid observations
- [ ] Oracle timestamps lack both monotonicity and an absolute maximum age — test zero lower bounds and recovery after updater or sequencer downtime
- [ ] Standard oracle interface matches function signatures but violates integrator semantics for round selection, timestamps, freshness metadata, or sentinel values
- [ ] ERC-4626 inflation / donation attack — test empty and low-liquidity states; virtual assets/shares must offset donations and nonzero assets must not silently mint zero shares
- [ ] Vault rounding direction (should round in favour of the vault, not the user)
- [ ] Missing slippage / deadline parameters on swaps or external share-based deposits — require a caller-supplied or independently calculated minimum output, not merely nonzero output
- [ ] Sandwich attack exposure on AMM swaps
- [ ] Liquidity removal griefing (attacker removes liquidity before victim's swap settles)
- [ ] Yield sniping / harvest timing attack — pending rewards are omitted from `totalAssets` during mint, deposit, withdraw, or redeem; account for pending yield or harvest before operations
- [ ] Invalid utilization or rate-model domain — prove bounds under donations, rounding, empty pools, and cash/accounting divergence; reject or cap impossible utilization and rates
- [ ] Admin parameter update causes instant liquidation — changing collateral factor / liquidation threshold takes effect immediately on existing positions; require a time-lock or gradual ramp so users can react
- [ ] Async withdrawal loss — close the completed request using its full nominal amount, reconcile actual receipts separately, and recognize slashing or conversion loss explicitly
- [ ] Pyth oracle `getPriceUnsafe` — returns prices without any staleness check; always use `getPriceNoOlderThan` or manually assert `publishTime >= block.timestamp - maxAge`; never hardcode `minPublishTime = 0`
- [ ] Chainlink `minAnswer` / `maxAnswer` circuit-breaker — if the aggregator is at its configured floor or ceiling price, the feed is reporting a clamped value during a market crash or spike; check `answer > minAnswer && answer < maxAnswer`
- [ ] Oracle decimals / scaling mismatch — feed decimals, token decimals, and protocol precision constants are normalized incorrectly
- [ ] Negative or zero oracle answer accepted — signed oracle values are cast to unsigned values or accepted as valid prices
- [ ] L2 sequencer downtime not checked — Chainlink L2 sequencer uptime feed or equivalent guard missing before oracle-dependent actions
- [ ] ERC-4626 preview / convert inconsistency — `previewDeposit`, `previewMint`, `previewWithdraw`, `previewRedeem`, `convertToShares`, and `convertToAssets` disagree in exploitable ways
- [ ] `maxDeposit`, `maxMint`, `maxWithdraw`, or `maxRedeem` overstates what can actually execute
- [ ] Settlement-token conversion drift — exact-close paths must tolerate donations, yield, losses, exchange-rate changes, and rounding without overpayment or stranded debt
- [ ] Vault NAV includes refundable credits, temporary rebates, reserves, unrealized liabilities, or pending exits as distributable assets
- [ ] Principal reaches zero while strategy yield remains — terminal withdrawal and harvest paths must recover surplus without underflow or zero-allocation deadlock
- [ ] Liquidation eligibility is not tied to an activated, funded loan, or debt repayment, protocol fees, and liquidator rewards are not traced as distinct buckets from seized proceeds; never validate payouts against post-seizure debtor balances

### 2g. Frontrunning & MEV

- [ ] Transaction ordering dependence — privileged maintenance or exact-amount execution assumes mutable pre-state; bind expected state or safe bounds and make the transition atomic
- [ ] Commit-reveal scheme absent where randomness or secret is needed
- [ ] Approve / `increaseAllowance` race condition (ERC-20 double-spend via frontrun)
- [ ] Permit phishing — `permit()` signature valid across contexts
- [ ] Backrunning / JIT liquidity attacks on Uniswap V3 positions
- [ ] CREATE2 / CREATE3 salt or deployment authorization omits caller, configuration, recipient, or nonce — bind the full context, restrict deployment, or use commit-reveal
- [ ] Composed permit or signature front-run griefing — make authorization idempotent or bind it to the enclosing action; continue only after verifying allowance or intended state is sufficient
- [ ] Governance proposal frontrunning — attacker observes intended governance action and submits, cancels, queues, or executes a competing action first
- [ ] Vote buying / flash-loan governance — voting power can be borrowed or temporarily acquired at the snapshot used for governance decisions
- [ ] First-writer-wins registry assigns different semantics by caller privilege — restrict, precommit, or safely revise privileged classification
- [ ] Global or cross-domain identifier race — bind user-selected identifiers to creator, domain, and nonce, use commit-reveal, or reserve them atomically across independent mempools and finality windows
- [ ] Scarce capacity can be cheaply acquired and released to manipulate availability, utilization, pricing, or rates; evaluate attacker net cost under adversarial ordering
- [ ] Permissionless partial action reduces debt or another exact target before execution; cap effective amounts at current state or accept non-reverting user bounds

### 2h. Signature & Replay

- [ ] Missing `nonce` in signed messages — replay on same chain
- [ ] Missing `chainId` in signed messages — replay on forked / other chains
- [ ] Missing contract address in signed messages — replay across contracts
- [ ] Signature malleability — using `ecrecover` directly without OpenZeppelin `ECDSA`
- [ ] `ecrecover` returns `address(0)` on invalid signature — not checked
- [ ] EIP-712 domain separator not including `block.chainid` (for forked chains)
- [ ] Missing EIP-1271 support where smart contract wallets are expected signers
- [ ] EIP-1271 validity assumed stable between off-chain admission and on-chain batch execution — use irrevocable approval or isolate mutable signature failures
- [ ] Domain separator not invalidated across upgrades, forks, or verifying-contract changes
- [ ] No nonce cancellation / expiry path for long-lived signatures
- [ ] Signature binds insufficient context — amount, recipient, deadline, action type, and contract-specific intent are not all included
- [ ] Signing function is an unrestricted oracle — inventory legacy, internal, and alternate routes; authorize callers, constrain the message schema, and domain-separate action, chain, and context
- [ ] Permit signer does not own the tokens when downstream authorization is consumed — trace custody and spender at the exact integration point

### 2i. Randomness & Timestamps

- [ ] `block.timestamp` used as a source of randomness
- [ ] `blockhash` used as a source of randomness (manipulable by miners, only last 256 blocks)
- [ ] Timestamp dependence for critical logic (miners can shift ~15 seconds)
- [ ] `block.number` used as a time proxy across chains with different block times
- [ ] Caller-supplied reward or lifecycle timestamp is not bound to authoritative state, ordered, or bounded; helper silently substitutes `block.timestamp`
- [ ] Mutable cooldown or timing parameter retroactively changes an in-flight user's deadline instead of snapshotting the original configuration

### 2j. Denial of Service (DoS)

- [ ] Unbounded or nominally capped collection processing — prove worst-case execution fits each target chain's usable gas limit, especially on critical exit and transfer paths
- [ ] Single failing external call blocks progress for all users (push payment pattern)
- [ ] Attacker can grow lifecycle arrays or leave stale entries until terminal cleanup becomes unexecutable
- [ ] Create-and-destroy lifecycle leaves global identifiers reserved indefinitely; release reservations or impose meaningful cost and per-user limits
- [ ] `selfdestruct` used to forcefully send ETH to a contract that relies on `address(this).balance`
- [ ] Governance quorum DoS — attacker accumulates tokens to block proposals
- [ ] Gas griefing — attacker passes insufficient gas to sub-call causing silent revert in caller
- [ ] Batch processing DoS via malicious recipient — iterating over caller-controlled addresses and calling each externally; one reverting recipient blocks the entire batch; wrap each call in `try/catch` or use a pull-payment pattern
- [ ] Native ETH accounting DoS — contract assumes `address(this).balance` equals internally tracked deposits despite forced ETH or accidental transfers
- [ ] Refund griefing — mandatory refund to a malicious receiver blocks the primary action
- [ ] Global permissionless quota counts gross recyclable flow — analyze attacker net cost and prefer per-user limits, cooldowns, or net-flow accounting
- [ ] Stateful limiter resets or misinterprets accumulated usage after limits, windows, or rates change; checkpoint usage under the old configuration before starting the new interval
- [ ] Monotonic quota assumes an operation is terminal without enforcing terminal state, or an exit omits global or per-market capacity updates, allowing repeated enter/exit or migration cycles to exhaust capacity
- [ ] Terminal claim flag can be set before a future bucket stops accepting value, permanently blocking later deposits or withdrawal requests
- [ ] Percentage or concentration admission rule has no reachable bootstrap path at zero or very small supply given minimum action granularity
- [ ] Repeated locally bounded updates or faulty compound guards permit unbounded parameter ratcheting
- [ ] Global pause or degraded mode can be sustained cheaply through split positions or partial hedges and lacks safe escape paths for unrelated users
- [ ] Precompile, native contract, or host function gas schedule underprices its full storage and computation footprint and can be amplified by repeated calls

### 2k. Proxy & Upgradeability

- [ ] Storage collision between proxy and implementation (non-EIP-1967 slot usage)
- [ ] Uninitialized implementation contract — disable initializers on implementations and assess implementation storage separately from clone or proxy instance storage
- [ ] UUPS: missing `_authorizeUpgrade` override — anyone can upgrade
- [ ] Transparent proxy: admin / user function selector clash
- [ ] `delegatecall` to implementation that calls `selfdestruct` — destroys proxy
- [ ] Constructor logic in upgradeable contract (runs on impl, not proxy)
- [ ] Missing storage gaps in upgradeable base contracts — base contracts without `uint256[N] private __gap` cause storage collisions when new state variables are added in a future upgrade
- [ ] Storage layout incompatibility across upgrades — variable insertion, deletion, reordering, type change, or inheritance change corrupts proxy state
- [ ] Reinitializer misuse — version can be reused, skipped, or called by the wrong role
- [ ] Upgrade authority can upgrade to malicious implementation without timelock, multisig, or emergency review
- [ ] Proxy deployment and initialization are separate, front-runnable transactions — initialize atomically or strictly authorize initialization and verify deployment receipts
- [ ] Upgrade changes an asset address without handling legacy assets still delivered during transition; validate the actual token received in balance-delta accounting

### 2l. Token Standards & Compliance

- [ ] Non-standard ERC-20 (no return value on `transfer`) — use `SafeERC20`
- [ ] Fee-on-transfer tokens — balance delta not checked after transfer
- [ ] Rebasing / elastic supply tokens — cached balance becomes stale
- [ ] ERC-721 `safeTransfer` to non-receiver contract — lockup
- [ ] ERC-1155 batch transfer callback reentrancy
- [ ] Missing `supportsInterface` / ERC-165 registration
- [ ] Incorrect `decimals()` assumption — hardcoded 18 for non-18 decimal tokens
- [ ] Native ETH / WETH mismatch or dust — trace remainders through wrap, unwrap, deposit, and redeem; returned accounting must match asset movement, and pre-existing dust must be swept or recoverable
- [ ] ERC-20 approval incompatibility — tokens requiring allowance reset to zero, blocklists, pausable tokens, or tokens with hooks break protocol assumptions

### 2m. Gas & Storage

- [ ] Redundant `SLOAD` inside loops — cache storage variables locally
- [ ] Struct fields not packed into minimum storage slots
- [ ] Missing `immutable` / `constant` for values set once or at compile time
- [ ] `memory` used where `calldata` would suffice for read-only params
- [ ] String / bytes error messages — use custom errors instead
- [ ] Dead code / unreachable branches wasting deploy gas
- [ ] `emit` inside loops — high gas cost at scale

### 2n. Compiler & Language Pitfalls

- [ ] Floating pragma (`^0.8.x`) — lock to exact version in production
- [ ] Use of deprecated / removed features (`suicide`, `sha3`, `throw`)
- [ ] Assembly blocks without safety comments / invariant proofs
- [ ] `abi.encodePacked` with dynamic types — hash collision risk (use `abi.encode`)
- [ ] Short-circuit evaluation absent — expensive right-hand condition always evaluated
- [ ] Shadowed state variables / function parameters
- [ ] Uninitialized local storage pointer (pre-0.5, but flag in any older code)
- [ ] Inline assembly memory safety violations — free memory pointer, scratch space, returndatacopy bounds, or dirty upper bits mishandled
- [ ] `msg.value` reused across loops or multicalls — one payment is credited multiple times
- [ ] Masked or decoded value is not validated against its complete domain before downstream use — enforce configured bit width, supported-bit membership, and required nonzero projections; test `2^N` and unsupported-bit-only inputs

### 2o. Miscellaneous

- [ ] Hardcoded addresses (chain-specific, breaks on forks / L2 deployments)
- [ ] Missing events on critical state changes (breaks off-chain indexing)
- [ ] Incorrect NatSpec / misleading documentation (auditors and integrators rely on it)
- [ ] Contract size limit (24 kB EIP-170) — check at compile time
- [ ] Centralization risk — single EOA with full admin power, no time-lock or multi-sig
- [ ] No time-lock or historical checkpoint on critical parameter changes; query governance rules at each proposal's snapshot, and never retroactively alter finalized outcomes or accrued user state
- [ ] `DEFAULT_ADMIN_ROLE` self-admin risk — admin can grant/revoke itself or all roles without delay or secondary control
- [ ] Missing two-step role/admin transfer — wrong address assignment can permanently lock privileged operations
- [ ] Emergency controls incomplete — pause, unpause, rescue, withdrawal, and upgrade paths do not cover realistic incident response, or a temporary bypass can persistently remove guards, modules, roles, or upgrade controls
- [ ] L2 / cross-chain address aliasing or messenger authentication mistake — sender validation uses the wrong domain, alias, endpoint, or trusted remote

---

## 3. Sub-Auditor Dispatch

When available and authorized, run **three sub-auditors in parallel** using the available agent runtime. If sub-agents are unavailable or were not requested, emulate the same three passes sequentially in the current assistant and clearly state that fallback mode was used. Give each sub-auditor its own agent and model as `../reviews/code-review/SKILL.md` describes (Agents and Models for the Passes): several installed agents are spread across the passes, a single agent spreads them across its models, and one model is reported as "single model".

Each sub-auditor must independently run the **entire** master checklist and threat model. The focus areas below are not exclusive ownership; they are where each pass must apply extra depth, adversarial reasoning, and PoC effort.

| Auditor   | Runtime                 | Full Checklist Requirement | Primary Deep-Dive Focus                                                                                     |
| --------- | ----------------------- | -------------------------- | ----------------------------------------------------------------------------------------------------------- |
| **Alpha** | independent agent/pass  | Sections 2a-2o             | 2a Reentrancy · 2b Integer & Arithmetic · 2c Access Control · 2d Logic & Business Logic · 2e External Calls |
| **Beta**  | independent agent/pass  | Sections 2a-2o             | 2k Proxy & Upgradeability · 2l Token Standards · 2m Gas & Storage · 2n Compiler Pitfalls · 2o Miscellaneous |
| **Gamma** | independent agent/pass  | Sections 2a-2o             | 2f Flash Loan & DeFi · 2g Frontrunning & MEV · 2h Signature & Replay · 2i Randomness & Timestamps · 2j DoS  |

Pass each sub-auditor:

1. The full source of every contract in scope (inline in the prompt).
2. The Solidity version, optimizer settings, EVM target, chain targets, and external dependencies.
3. The threat model and invariants from Section 1a above.
4. Relevant tool output from Section 1b above.
5. The entire master checklist from Section 2.
6. Its primary deep-dive focus areas from the table above.
7. The structured output format from Section 5 below.
8. The instruction: **"Be thorough and critical — false negatives are worse than false positives at this stage. Work through every checklist item explicitly. Apply extra depth to your assigned focus areas, but do not skip or lightly hand-wave the rest. Validate each suspected issue against an executable or reachable code path."**

Do **not** proceed to synthesis until all three sub-auditors have responded.

Record the agent and model of each sub-auditor in the report header. A sub-auditor that fails or returns nothing runs again on the next model available.

---

## 4. Finding Severity Scale

| Level                | Criteria                                                                               |
| -------------------- | -------------------------------------------------------------------------------------- |
| 🔴 **Critical**      | Direct loss of funds, complete access control bypass, or contract bricking             |
| 🟠 **High**          | Likely exploit under realistic conditions; significant financial or operational impact |
| 🟡 **Medium**        | Possible exploit under specific conditions; moderate impact                            |
| 🔵 **Low**           | Best-practice violations, minor inefficiencies, or low-impact edge cases               |
| ⚪ **Informational** | Code quality, NatSpec gaps, gas micro-optimisations, style                             |

Severity must consider both **impact** and **likelihood**:

- Upgrade severity when an issue is reachable by any unprivileged caller, requires little capital, has a simple exploit path, or affects core assets.
- Downgrade severity when exploitation requires trusted-role compromise, unrealistic liquidity, paused/deprecated code, or user-accepted centralization assumptions.
- Do not classify purely theoretical issues as Critical or High without a concrete exploit path or credible preconditions.

---

## 5. Sub-Auditor Output Format

Instruct each sub-auditor to return findings in this exact structure:

```
---
**ID:** ALPHA-001  (or BETA-001 / GAMMA-001)
**Title:** [Short title]
**Severity:** Critical | High | Medium | Low | Informational
**Invariant:** [The `INV-<AREA>-<NNN>` ID this breaks, or "new" plus the invariant it implies]
**Location:** [ContractName.sol — function name — line range if known]
**Affected Assets:** [ETH / token / shares / governance / availability / none]
**Likelihood:** High | Medium | Low
**Preconditions:** [What must be true for exploitation]
**Description:** [Clear explanation of the vulnerability]
**Impact:** [What an attacker can achieve]
**Exploit Path:** [Step-by-step attack path, or "No practical exploit identified"]
**Proof of Concept:** [For Critical and High: REQUIRED, as a failing Foundry test written under `test/`, named `test_<ID>_<shortName>`, that fails against the current code for the stated reason. For Medium and below: a minimal scenario, snippet, or "Not provided".]
**Recommendation:** [Concrete fix]
**Confidence:** High | Medium | Low
---
```

A Critical or High finding without a failing test is incomplete: the fix needs something to turn green, and a reviewer needs to reproduce the break without rebuilding the attack by hand. Where the break genuinely cannot be expressed as a test, say why in the Proof of Concept field instead of leaving it empty. The test goes in a new file under `test/`; never edit the contracts or write the fix.

If a finding breaks an invariant that was not declared in Section 1a, add it to the registry with a new ID and a stub, and mark its source as this finding.

At the end of all findings, append a **Checklist Coverage** table: for every checklist item in Sections 2a-2o, mark it ✅ (checked — no issue), ⚠️ (checked — finding raised), or N/A (not applicable to this contract). Never skip items silently. Also mark whether the item was in the auditor's primary deep-dive focus.

Also append a short **Summary** paragraph (3–5 sentences) on the overall security posture for your focus area.

---

## 6. Synthesis Rules

After collecting all three reports:

1. **Merge** all findings into a single list grouped by severity.
2. **Deduplicate** — when multiple auditors flag the same vulnerability, keep the most detailed description and add a note: _"Confirmed by N auditors — higher confidence."_
3. **Compare disagreements** — when only one auditor flags an issue, explicitly decide whether it is a real finding, false positive, accepted risk, or needs more evidence.
4. **Re-evaluate severity** — findings confirmed by sub-auditors on 2+ different models may be upgraded one level if the combined evidence warrants it, but do not upgrade without a concrete exploit path.
5. **Validate reachability** — check whether each finding is actually reachable through public/external flows, privileged flows, callbacks, delegatecalls, upgrades, or cross-chain messages.
6. **Do not discard** any finding without a written reason.
7. **Record false positives** — if a sub-auditor finding is rejected, include a short rejected-findings note with the reason.
8. **Merge checklist tables** — produce a single coverage table showing every item from all 15 sections and each auditor's status, plus a final lead-auditor conclusion.

---

## 7. Audit Report Template

Produce the report in this format and always write it to a Markdown file in the audited repository. Prefer `audits/YYYY-MM-DD-solidity-audit.md` when an `audits/` directory exists; otherwise create `audits/` and use that path. The chat response may summarize the report, but the full audit artifact must be saved before the audit is considered complete.

```markdown
# Smart Contract Audit Report

**Date:** [DATE]
**Audited by:** Alpha ([agent / model]) · Beta ([agent / model]) · Gamma ([agent / model]) — independent passes with lead synthesis
**Execution Mode:** parallel sub-agents / fallback sequential; [N] models or single model
**Contracts in Scope:** [LIST]
**Solidity Version:** [VERSION]
**Chain / Deployment Context:** [CHAIN(S), deployed/pre-deploy/upgrade/diff]
**Total Findings:** [N] — [C] Critical · [H] High · [M] Medium · [L] Low · [I] Informational

---

## Scope, Assumptions & Invariants

[Assets at risk, trusted roles, attacker capabilities, accepted risks, and key invariants.]

---

## Tooling Results

[Commands run, pass/fail status, notable warnings, and unavailable tools.]

---

## Executive Summary

[2–4 sentences on overall security posture.]

---

## Findings

### 🔴 Critical

[Findings or "None"]

### 🟠 High

[Findings or "None"]

### 🟡 Medium

[Findings or "None"]

### 🔵 Low

[Findings or "None"]

### ⚪ Informational

[Findings or "None"]

---

## Multi-Auditor Confidence

[List findings flagged by 2+ auditors and note the confidence uplift. Also list single-auditor findings that remain valid after lead review.]

---

## Rejected / De-Scoped Findings

[False positives, accepted risks, or out-of-scope issues with reasons.]

---

## Checklist Coverage

| Section | Item                       | Alpha         | Beta          | Gamma         | Lead          |
| ------- | -------------------------- | ------------- | ------------- | ------------- | ------------- |
| 2a      | Single-function reentrancy | ✅ / ⚠️ / N/A | ✅ / ⚠️ / N/A | ✅ / ⚠️ / N/A | ✅ / ⚠️ / N/A |
| …       | …                          | …             | …             | …             | …             |

---

## Recommendations Summary

Prioritised action list:

1. [Most urgent]
2. …

---

## Auditor Notes

**Alpha (Reentrancy, Arithmetic, Access Control, Logic, External Calls):** [Summary]
**Beta (Proxy, Tokens, Gas, Compiler, Misc):** [Summary]
**Gamma (DeFi, MEV, Signatures, Randomness, DoS):** [Summary]
```

---

## 8. Post-Report Interaction

After presenting the report, always ask:

```
What would you like to do next?

  [1] Fix all Critical and High findings now
  [2] Fix a specific finding (tell me which ID)
  [3] Fix everything (all severities)
  [4] Generate a fixes-only diff without applying changes
  [5] Re-export or update the Markdown report file
  [6] Re-audit after I make manual changes
  [7] Nothing — this report is enough for now
```

Act on the user's choice immediately without asking for further confirmation.

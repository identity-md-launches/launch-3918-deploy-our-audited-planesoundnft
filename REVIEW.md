# Mainnet implementation review

This is the implementer's verification record. Independent review of the final manifest and a live deployment remain with IMD. No transactions were signed or sent.

## Changes from launch 3912

I compared the downloaded source, test and dependency files with the Git blob IDs at the [requested commit](https://github.com/identity-md-launches/launch-3912-build-test-independently-review/tree/c33ac7687c106d25d9ea1c5a3e48b477142b6cf4). The NFT, metadata, SVG and withdrawal source files are unchanged. The [binder constructor](src/PlaneSoundBinder.sol) retains the original nonzero and distinct-address checks and additionally rejects any collection pair other than the requested Mainnet addresses in order. This protects against a configuration error that would otherwise be permanent. The launch still has to supply the correct newly deployed Sound address. Neither testnet collection is included.

I compiled the original application sources and the adapted sources with the same Mainnet profile. Both ABIs, both runtime bytecode templates and the positions of the immutable values matched. NFT creation code also matched. The binder creation code changed to validate the pair. Both builds had no unresolved library references. This comparison uses CBOR metadata disabled in both builds. It does not claim identity with a deployed testnet instance.

## Mainnet evidence and test scope

Read-only Ethereum RPC checks used [block 26,716,193](https://etherscan.io/block/26716193), hash `0x84742cdf69aeb5a48e97b3e1e20d34698f775b6cb66394148da5fea81f620fed`. Both contracts had code and returned true for ERC-721 interface ID `0x80ac58cd`.

| Collection | Symbol | Runtime bytes | Keccak-256 of runtime |
| --- | --- | ---: | --- |
| [Tiled Planes Art](https://etherscan.io/address/0x90066f1ad63fee0d9240b4aad0df456fcc8697e0) | PLANES-ART | 20,865 | `0xf3932fee2e2fc8399cbdc9cb66730d468002713dc8a17e16478b8497755131e9` |
| [Tiled Planes Levels](https://etherscan.io/address/0x96f6763d41298f8e4cc7f7a30e8f54c8c30c0df5) | PLANES-LEVEL | 8,833 | `0x5ec22e49d4a76bc5aeae24277ea8f9f70024c6f75fbf38f7eb5229983927cb05` |

[PlaneRuntime.sol](test/fixtures/PlaneRuntime.sol) stores the two `eth_getCode` outputs as small chunks for solc 0.8.26. The [fixture](test/fixtures/MainnetPlanes.sol) checks their reconstructed hashes at the exact addresses. For a fresh check, repeat `eth_getCode` with block tag `0x197a821` and hash the decoded bytes. The fixture runs the actual ERC-721 functions for approvals, transfers and ownership checks. It supplies only the storage needed for those operations.

At that block Art reported four mints. IDs 1–4 belonged to the treasury. Levels reported zero mints and `ownerOf(1)` reverted. [Mainnet tests](test/Mainnet.t.sol) reproduce that ownership and rejection. Art transfers also require the category keys, bitmap and counts in mapping slots 11, 14 and 15. The initial fixture with only ERC-721 ownership and balances failed on transfer. I restored the extra data using the block's storage values and reran the tests.

Successful Level binds use synthetic ownership. The invariant suite also supplies hypothetical owners and additional IDs. These offline tests cover the binder against the deployed code. They do not replay an entire fork, exercise external minting or prove a successful Level bind against a live issued token. Recheck both dependencies before deployment and confirm Level integration when an issued token is available.

## Checks and results

A clean export containing only `foundry.toml`, `src/`, `lib/` and `test/` without scratch files compiled 61 files offline. The full suite passed 68 tests in 11 suites at the [specified seed](README.md#offline-build-and-tests), with no skips. Formatting passed. The [invariant](test/invariant/SoundWorldInvariant.t.sol) ran 256 sequences of 64 actions with zero handler reverts. All 68 tests also passed with the alternate seed. Reproduce that run and the extended fuzz checks with the following commands.

```sh
forge test --offline --fuzz-seed 0xda77270d041edad9d0e2dea316f67419122b5debf05559ba72488fe119bd143f --fuzz-runs 1024
forge test --offline --fuzz-seed 0x564153885495b130ae5abe67b675b23af2851efe2d95b05b3a49d2dc6a473da7 --match-test '^testFuzz' --fuzz-runs 10000
```

The extended run exercised five properties with 10,000 cases each. Four properties use inline limits of 512 and one uses 128. All ten passed.

| Area | Evidence |
| --- | --- |
| Mint, validation and royalties | [NFT](test/PlaneSoundNFT.t.sol), [validation](test/Validation.t.sol) and [recipe](test/RecipeProperties.t.sol) tests cover typed identity, changed string padding, duplicate rejection, alphabets, invalid nested fields, transfers and maximum sale price. The cap test sets the counter to 9,999 before real mint attempts at the boundary. |
| Metadata | [Literal JSON](test/Metadata.t.sol) and [generated inputs](test/MetadataProperties.t.sol) exercise fixed-point conversions, signed melodies, escaping, optional bundle URLs, Base64 decoding and all 12 positions per layer. |
| Authorization and accounting | [Binder tests](test/PlaneSoundBinder.t.sol) and [handler](test/invariant/SoundWorldHandler.sol) cover ownership changes, unauthorized approvals, exact fees, all recipient overlaps, credits, claims, forced surplus and final creditor exit. The model checks actual balances against independent liabilities. |
| External calls | [Adversarial flows](test/AdversarialFlows.t.sol), [receivers](test/Receivers.t.sol) and [wallet gas](test/WalletGas.t.sol) check callback state, atomic rollback, refusal, reentry and successful work at minimum passing gas. |
| Launch | [Mainnet rehearsal](test/Mainnet.t.sol) creates exactly two applications in one CREATE2 batch on chain ID 1 with no dependency code present, checks predictions, size limits and reachable forbidden opcodes, then exercises both bindings and claims with the runtime fixtures. |

| Contract | Runtime bytes | Creation bytes | Initcode with arguments |
| --- | ---: | ---: | ---: |
| PlaneSoundNFT | 20,962 | 21,823 | 21,823 |
| PlaneSoundBinder | 2,090 | 2,587 | 2,683 |

The local two-contract batch used 4,780,514 gas before live factory and transaction overhead. A full seven-layer mint measured 1,278,928 gas including caller encoding. The first bind with three payees used 143,273 gas including caller overhead.

The two cold seven-layer `tokenURI` fixtures used 1,722,350 and 1,723,958 gas including return copying. Both contain 224 signed notes, a 64-byte name and a 96-byte CID. The larger measurement is about 10.3% of the 16.77 million budget. The regression ceiling is four million. The focused Foundry gas report measured a maximum of 1,718,809 inside `tokenURI` for these calls.

## Static analysis and residual risks

Slither's high-severity pass returned **zero findings**. The original dependency tree triggered `incorrect-exp` in an unused OpenZeppelin `mulDiv` routine that uses intentional XOR. The local [Math subset](lib/openzeppelin-contracts/contracts/utils/math/Math.sol) retains only the original `log10` and `log256` functions used by Strings. This also removes the unused Panic dependency.

The high and medium pass reported seven medium results. Six are default-empty string accumulators or optional output in the [metadata renderer](src/SoundMetadata.sol) and [rhythm card](src/RhythmCard.sol). Solidity initializes these memory strings to empty. Literal and generated JSON and SVG tests cover those paths. The seventh is OpenZeppelin [Base64](lib/openzeppelin-contracts/contracts/utils/Base64.sol) computing four output bytes for each rounded-up three-byte input group. That order is intentional and the round-trip tests check it.

Foundry flagged a revert inside the bounded seven-layer validation loop and the ETH call preceding the reentrancy guard's reset. A single invalid layer must reject the whole world. [Withdrawals](src/PullPayments.sol) clear the credit with the lock already held, pay only the claimant and revert atomically on refusal. Tests exercise both warnings. No finding was suppressed.

Public mempool ordering can let another account claim a copied recipe first. The hash proves exact tuple identity and the recorded minter, without proving authorship or audio uniqueness. A payee that cannot receive ETH or invoke the claim can strand its own credit. Forced ETH is unallocated and cannot be swept. Player compatibility, publisher availability and archive contents require external verification. The manifest-dependent protected checks, actual factory simulation and explorer verification are outstanding release steps.

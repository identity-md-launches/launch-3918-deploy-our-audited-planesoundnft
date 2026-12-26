# Tiled Planes Sound World

The Ethereum Mainnet release consists of [PlaneSoundNFT](src/PlaneSoundNFT.sol) and [PlaneSoundBinder](src/PlaneSoundBinder.sol). A composer can mint a permanent Sound World. A plane owner can choose that world as a soundtrack. The two contracts account for ETH independently. Neither has an administrator, upgrade path, transfer tax or sweep function.

The source comes from [launch 3912 at c33ac7687c106d25d9ea1c5a3e48b477142b6cf4](https://github.com/identity-md-launches/launch-3912-build-test-independently-review/tree/c33ac7687c106d25d9ea1c5a3e48b477142b6cf4). The [reference specification](https://pds.ein.place/drop/launch-20261223/plane-sound-nft-spec.md) had SHA-256 `14b857ed90000e3b154aeaeb1cf56dc500cafc2f6470ab36efda31bd82d6917d`. The Mainnet brief supersedes that document's testnet deployment plan. The binder retains the three-address constructor and additionally checks both Mainnet collection addresses in order. [REVIEW.md](REVIEW.md) records source comparisons, tests, gas, static analysis and remaining release checks.

## Deployment handoff

Use the contracts-only factory flow on **Ethereum, chain ID 1** with zero ETH at construction. The immutable treasury in both ledgers is **`0x293a101C65A367263141E0F354f1c6fCD190CEf3`**. Its only special economic right is to receive the specified payments. The factory has no privileges.

| Order | Contract | Constructor arguments, in order |
| --- | --- | --- |
| 1 | `PlaneSoundNFT` | None |
| 2 | `PlaneSoundBinder` | `$contract:PlaneSoundNFT`, `0x90066F1aD63Fee0D9240b4aAD0DF456fCC8697E0`, `0x96f6763D41298f8E4CC7F7A30e8f54c8C30c0DF5` |

The first argument resolves to the preceding Mainnet deployment. The next two are the existing [PlaneArtNFT](https://etherscan.io/address/0x90066f1ad63fee0d9240b4aad0df456fcc8697e0) and [PlaneLevelCascade](https://etherscan.io/address/0x96f6763d41298f8e4cc7f7a30e8f54c8c30c0df5). Constructors make no external calls. The launch includes no additional deployments, initializers, fungible tokens, liquidity pools or test collections. Both supporting libraries are internal. The shared payment contract is abstract.

The manifest stage supplies the ordered references above. The IMD deployer checks chain ID, bytecode, constructor arguments and treasury, simulates the complete batch and submits it after independent review. The contracts check addresses and rely on the deployment service for chain selection. The local command for rehearsing this order is `forge test --offline --match-contract MainnetTest -vv`. Only the authorized launch service can call the live factory.

## Offline build and tests

Use Foundry with Solidity 0.8.26 already installed. The profile targets Cancun with 200 optimizer runs, IR compilation and no CBOR metadata. Tests run without RPCs, account keys, FFI or filesystem grants.

```sh
forge build --offline
FOUNDRY_FUZZ_SEED=0x564153885495b130ae5abe67b675b23af2851efe2d95b05b3a49d2dc6a473da7 forge test --offline
forge fmt --check
forge build --offline --sizes
forge test --offline --match-test 'test(Gas|FullMetadata|Mainnet)' -vv
```

Dependencies are ordinary files copied from the pinned commit. They include [forge-std v1.9.7](lib/forge-std/LICENSE-MIT) (also [Apache 2.0](lib/forge-std/LICENSE-APACHE)) and an [OpenZeppelin Contracts 5.4.0](lib/openzeppelin-contracts/LICENSE) subset. The local `Math.sol` includes only the two functions required by `Strings.sol`. The test fixtures include the external contracts' Mainnet runtimes for offline execution. No test calls the live network.

## Minting and provenance

The collection name is **Tiled Planes Sound World** and the symbol is **PLNSND**. Call `recipeHash(input)` to validate a world and `recipeClaimed(hash)` to check availability. Send exactly **0.005 ETH** to `mintSoundWorld(input)`. It safely mints to the caller, emits `SoundWorldMinted` and credits the whole payment to the treasury. Contract callers must accept the ERC-721 receiver hook. IDs run from 1 to 10,000, with no burns or additional issuance paths.

Each valid input commits to `keccak256(abi.encode(input))` of one typed tuple in [declaration order](src/PlaneSoundNFT.sol). Identity includes case, whitespace, epoch, the optional bundle fields, every flag, layer order and the signed notes in order. Caller, token ID and irrelevant calldata padding are excluded. The first successful mint claims the recipe permanently. Preflight cannot reserve it. Read `soundWorld(id)`, `recipeHashOf(id)`, `creatorOf(id)`, `ownerOf(id)` and `totalSupply()` to recover state.

The one-layer fixture in [the NFT tests](test/PlaneSoundNFT.t.sol) produces `0xce501d8d07c1e94371496263614a93fd1d251a530fec6f9c1d171c3d0879015b`. This command reproduces the hash without a function selector.

```sh
cast abi-encode 'recipeHash((string,uint8,int16,uint16,bool,uint32,bytes32,string,(uint8,uint16,int16,int8,int16,uint8,int8,uint8,uint16,bool,bool,int8[])[]))' \
  '("Tile & Tide",2,-117,1005,true,7,0x0000000000000000000000000000000000000000000000000000000000000000,"",[(0,305,-5,-2,31,3,-1,0,108,true,false,[-128,0,127])])' | cast keccak
```

| Input | Accepted values |
| --- | --- |
| Name | 1–64 printable ASCII bytes, excluding both quotes, angle brackets and backslash |
| Scale, root, speed | Scale 0–4, root −1200…1200 cents, speed 250–4000 thousandths |
| Board and epoch | Boolean and uint32 |
| Bundle | Optional bytes32 archive hash and optional CID of up to 96 characters, entirely lowercase base32, uppercase base32 or base58btc |
| Layers and notes | 1–7 ordered layers, each with 1–32 signed int8 scale degrees |
| Voice, gain, pan | Voice 0–6, gain 0–3500 ten-thousandths, pan −1000…1000 thousandths |
| Octave, detune | −3…3 octaves, −1200…1200 cents |
| Rhythm | Pulses 0–12, rotation −120…120, direction 0–3, duration 10–1200 hundredths of a beat |
| Layer flags | Boolean `respond` and `muted` |

[ERC-2981](https://eips.ethereum.org/EIPS/eip-2981) quotes 200 basis points as `salePrice / 50` for the immutable composer, with treasury fallback for unknown IDs. Marketplaces handle royalty payment. Ordinary transfers are free. [ERC-4906](https://eips.ethereum.org/EIPS/eip-4906) support uses interface ID `0x49064906` and both event declarations. Immutable metadata has no updates to announce.

## Rendering and playback

Strip the `data:application/json;utf8,` prefix from `tokenURI(id)` and parse the JSON directly. Only the embedded SVG is Base64 encoded. In the [rhythm card](src/RhythmCard.sol), each concentric ring starts at twelve o'clock. Step `i` hits when `(i * pulses) % 12 < pulses`. Rotation shifts the pattern clockwise for positive values. Muted layers are dimmer. Direction controls playback.

[`properties.sound_theme`](src/SoundMetadata.sol) preserves the baseline's `ein-sound-theme/1` serialization. A loop has 12 beats with the `ein-clock/1` base interval of 10/27 seconds per beat. Speed, gain, pan and duration have both integer encodings and exact decimal playback fields. Scales in order are major, minor, pentatonic, whole and chromatic. Voices are glass, bell, kalimba, marimba, musicbox, pad and knock. Directions are forward, reverse, pingpong and orbit.

A nonempty CID adds `animation_url` with value `ipfs://<bundleCid>/index.html`. The CID and archive hash are independent. An empty string and a zero hash denote the on-chain-only mode. The validator checks the alphabet and length. Publishers remain responsible for actual CID validity, archive integrity, availability and player behavior.

## Binding and payments

Only the address returned by the chosen collection's `ownerOf(planeTokenId)` can call `bindSound(collection, planeTokenId, soundTokenId)` or `clearSound(collection, planeTokenId)`. ERC-721 approvals do not grant editing rights. Each bind, repeat or replacement costs exactly **0.001 ETH** and emits `SoundBound`. Clearing an existing binding is free and emits `SoundCleared`. A plane transfer passes control to the new owner and preserves its soundtrack. `boundSound(collection, planeTokenId)` returns zero when unbound.

| Recipient at bind execution | Basis points | Wei per bind |
| --- | ---: | ---: |
| Sound World holder | 8,000 | 800,000,000,000,000 |
| Original composer | 1,000 | 100,000,000,000,000 |
| Treasury | 1,000 plus any remainder | 100,000,000,000,000 |

The binder subtracts the holder and composer credits from the payment to obtain the treasury share. Coincident recipients accumulate all their shares. Past credits survive transfers, clears and replacements.

Each payee checks `pendingWithdrawals(account)` and calls `claimEarnings()` separately on each contract to collect its entire balance. A failed ETH transfer restores the credit. No other address can withdraw or redirect it. Contract payees need a way to call the ledger and receive ETH.

## After launch

1. The deployer verifies both sources and receipts, confirms the two treasury getters, checks the binder's `soundNFT()` against the first deployment and verifies both collection getters against the table. There are no settings to initialize. Wrong dependencies would require a new deployment.
2. Studios use confirmed addresses, index the mint, bind, clear and claim events, then query current state. Check plane existence before using a saved binding. An external collection's burn cannot notify the binder automatically.
3. Publishers verify any supplied archive commitment and isolate untrusted player HTML. Composers should consider transaction privacy because a pending recipe can be copied. The treasury pulls earnings on both ledgers. Holders and composers pull binding income from the binder.

use thiserror::Error;

#[derive(Debug, Error)]
pub enum Error {
    #[error("the account challenge has invalid Argon2id parameters")]
    AccountPowParams,
    #[error("account key must be an xpub with no derivation steps")]
    AccountKey,
    #[error("account xpub is for another network")]
    AccountKeyNetwork,
    #[error("address range overflows")]
    AddressRange,
    #[error("BitNames address must be 20 bytes, got {0}")]
    BitNamesAddressLength(usize),
    #[error("BitNames input {input} is not owned by its key index")]
    BitNamesAddressMismatch { input: usize },
    #[error("failed to authorize the BitNames transaction")]
    BitNamesAuthorization(#[from] plain_bitnames_types::error::Authorization),
    #[error("failed to derive a BitNames key")]
    BitNamesBip32(#[from] plain_bitnames_types::bip32::Error),
    #[error("failed to decrypt the message")]
    BitNamesDecrypt,
    #[error("invalid BitNames deposit address")]
    BitNamesDepositAddress,
    #[error("a name must not be empty")]
    BitNamesEmptyName,
    #[error("failed to encrypt the message")]
    BitNamesEncrypt,
    #[error("no BitNames signing key for key index {0}")]
    BitNamesMissingKey(u32),
    #[error("invalid BitNames message signature")]
    BitNamesSignature,
    #[error("invalid BitNames address")]
    BitNamesParseAddress(#[from] plain_bitnames_types::error::ParseAddress),
    #[error("invalid socket address {0:?}")]
    BitNamesSocketAddr(String),
    #[error("invalid encryption key")]
    BitNamesXpubkey,
    #[error("encryption key must be 64 bytes, got {0}")]
    BitNamesXpubkeyLength(usize),
    #[error("Coinshift address must be 20 bytes, got {0}")]
    CoinshiftAddressLength(usize),
    #[error("Coinshift input {input} is not owned by its address index")]
    CoinshiftAddressMismatch { input: usize },
    #[error("Coinshift address index {0} is out of range")]
    CoinshiftAddressIndex(u32),
    #[error("failed to authorize the Coinshift transaction")]
    CoinshiftAuthorization(#[from] coinshift_types::error::Authorization),
    #[error("failed to derive a Coinshift key")]
    CoinshiftBip32(#[from] coinshift_types::bip32::Error),
    #[error("no input belongs to the claimer")]
    CoinshiftClaimerInput,
    #[error("the claimer key does not match the claimer address")]
    CoinshiftClaimerKey,
    #[error("the L1 payment does not commit to this swap and claimer")]
    CoinshiftCommitment,
    #[error("Coinshift input {input} is locked to a swap")]
    CoinshiftEscrowInput { input: usize },
    #[error("escrow input {input} does not belong to the swap creator")]
    CoinshiftEscrowCreator { input: usize },
    #[error("escrow input {input} is not locked to this swap")]
    CoinshiftEscrowSwap { input: usize },
    #[error("Coinshift does not run on {0}")]
    CoinshiftNetwork(&'static str),
    #[error("invalid Coinshift address")]
    CoinshiftParseAddress(#[from] coinshift_types::error::ParseAddress),
    #[error("swap amount must be positive")]
    CoinshiftSwapAmount,
    #[error("CTIP transaction does not match the CTIP txid")]
    CtipTxid,
    #[error("CTIP output is not a treasury script")]
    CtipScript,
    #[error("deposit amount must be positive")]
    DepositAmount,
    #[error("failed to add key paths to the PSBT")]
    PsbtUpdate,
    #[error("no random bytes")]
    Random,
    #[error("invalid Thunder address")]
    ThunderParseAddress(#[from] thunder_types::error::ParseAddress),
    #[error("account key path is not m/84'/{coin_type}'/0'")]
    AccountPath { coin_type: u32 },
    #[error("invalid account xpub")]
    AccountXpub(#[source] miniscript::descriptor::DescriptorKeyParseError),
    #[error("address is for another network")]
    AddressNetwork(#[source] bitcoin::address::ParseError),
    #[error("amount overflow")]
    AmountOverflow,
    #[error("failed to derive a key")]
    Bip32(#[from] bitcoin::bip32::Error),
    #[error("failed to compute the BIP322 sighash")]
    Bip322Sighash,
    #[error("invalid mnemonic")]
    Bip39(#[from] bip39::Error),
    #[error("text does not fit in a QR code")]
    QrEncode(#[source] qrcodegen::DataTooLong),
    #[error("QR frame of {width}x{height} pixels needs {} RGBA bytes, got {len}", *width as u64 * *height as u64 * 4)]
    QrFrameSize { width: u32, height: u32, len: usize },
    #[error("CTIP is for slot {got}, the deposit is for slot {want}")]
    CtipSlot { want: u8, got: u8 },
    #[error("CTIP output {vout} is out of range, the transaction has {outputs} outputs")]
    CtipVout { vout: u32, outputs: usize },
    #[error("deposit destination is not valid: {reason}")]
    DepositDestination { reason: String },
    #[error("a transaction can hold one deposit to slot {slot}")]
    DepositSlotTwice { slot: u8 },
    #[error("a payment of {value_sats} sats is below the relay limit of {dust_sats} sats")]
    Dust { value_sats: u64, dust_sats: u64 },
    #[error("failed to derive an address")]
    DescriptorIndex(#[from] miniscript::descriptor::ConversionError),
    #[error("failed to derive an address")]
    Descriptor(#[from] miniscript::Error),
    #[error("a fee of {fee_sats} sats is below 1 sat/vB for {vsize} vB")]
    FeeBelowRelay { fee_sats: u64, vsize: u64 },
    #[error("fee rate {sat_per_vb} sat/vB is not valid")]
    FeeRate { sat_per_vb: f64 },
    #[error("inputs hold {available_sats} sats, but outputs and fee need {needed_sats} sats")]
    InsufficientFunds {
        available_sats: u64,
        needed_sats: u64,
    },
    #[error(
        "a withdrawal coin of {value_sats} sats has a mainchain fee of {mainchain_fee_sats} sats"
    )]
    WithdrawalFee {
        value_sats: u64,
        mainchain_fee_sats: u64,
    },
    #[error("input {input} has a key path that is not m/84'/coin'/0'/change/index")]
    InputKeyPath { input: usize },
    #[error("input {input} has a key path that is not a payment address of its site")]
    InputSitePath { input: usize },
    #[error("input {input} is not signed by this wallet")]
    InputKeyMismatch { input: usize },
    #[error("input {input} has no witness UTXO")]
    MissingWitnessUtxo { input: usize },
    #[error("no previous transaction for input {input}")]
    MissingPrevTx { input: usize },
    #[error("OP_RETURN data is {len} bytes, the limit is {max}")]
    OpReturnLength { len: usize, max: usize },
    #[error("unknown network {0:?}")]
    Network(String),
    #[error("no inputs")]
    NoInputs,
    #[error("no recipients")]
    NoRecipients,
    #[error("invalid address")]
    ParseAddress(#[from] bitcoin::address::ParseError),
    #[error("invalid PSBT")]
    Psbt(#[from] bitcoin::psbt::Error),
    #[error("failed to sign the PSBT")]
    PsbtSign(#[from] bitcoin::sighash::P2wpkhError),
    #[error("input {input} does not match its previous transaction")]
    PrevoutMismatch { input: usize },
    #[error("invalid protobuf message")]
    Proto(#[from] prost::DecodeError),
    #[error("invalid raw transaction")]
    RawTx(#[from] bitcoin::consensus::encode::Error),
    #[error("invalid script")]
    Script(#[from] bitcoin::script::PushBytesError),
    #[error("sidechain slot {0} is not from 0 to 255")]
    SidechainSlot(u32),
    #[error("site account key path does not match the site")]
    SiteAccountPath,
    #[error("site account is for another wallet")]
    SiteAccountWallet,
    #[error("BitNames input {input} pays a site, and only the seed can sign for it")]
    BitNamesSiteKey { input: usize },
    #[error("site payments do not support the chain {0:?}")]
    SiteChain(String),
    #[error("input {input} pays a site but has no sidechain slot")]
    SiteSlotMissing { input: usize },
    #[error("site input at index {index} is a change coin")]
    SiteChange { index: u32 },
    #[error("seed does not match the wallet view")]
    SeedMismatch,
    #[error("Solana address must be 32 bytes, got {0}")]
    SolanaAddressLength(usize),
    #[error("invalid JavaScript value")]
    Serde(#[from] serde_wasm_bindgen::Error),
    #[error("failed to authorize the Thunder transaction")]
    ThunderAuthorization(#[from] thunder_types::error::Authorization),
    #[error("Thunder address must be 20 bytes, got {0}")]
    ThunderAddressLength(usize),
    #[error("Thunder input {input} is not owned by its address index")]
    ThunderAddressMismatch { input: usize },
    #[error("Thunder address index {0} is out of range")]
    ThunderAddressIndex(u32),
    #[error("failed to derive a Thunder key")]
    ThunderBip32(#[from] thunder_types::bip32::Error),
    #[error("invalid Thunder deposit address")]
    ThunderDepositAddress,
    #[error("failed to encode the Thunder transaction")]
    ThunderJson(#[from] serde_json::Error),
    #[error("fee rate {fee_rate} sat/byte is below the minimum {min}")]
    FeeRateBelowMinimum { fee_rate: u64, min: u64 },
    #[error("the actor key does not match the transaction actor")]
    TruthcoinActorKey,
    #[error("Truthcoin address must be 20 bytes, got {0}")]
    TruthcoinAddressLength(usize),
    #[error("Truthcoin input {input} is not owned by its key index")]
    TruthcoinAddressMismatch { input: usize },
    #[error("amplify beta amount must be positive")]
    TruthcoinAmplifyAmount,
    #[error("failed to authorize the Truthcoin transaction")]
    TruthcoinAuthorization(#[from] truthcoin_dc_types::error::Authorization),
    #[error("give beta or initial liquidity, not both")]
    TruthcoinBetaAndLiquidity,
    #[error("failed to derive a Truthcoin key")]
    TruthcoinBip32(#[from] truthcoin_dc_types::bip32::Error),
    #[error("invalid decision ID")]
    TruthcoinDecisionId(#[from] truthcoin_dc_types::error::InvalidDecisionId),
    #[error("decision ID must be 4 bytes, got {0}")]
    TruthcoinDecisionIdLength(usize),
    #[error("invalid Truthcoin deposit address")]
    TruthcoinDepositAddress,
    #[error("no input belongs to the market author")]
    TruthcoinMarketAuthorInput,
    #[error("market ID must be 6 bytes, got {0}")]
    TruthcoinMarketIdLength(usize),
    #[error("failed to measure the Truthcoin transaction")]
    TruthcoinMeasure(#[from] bincode::Error),
    #[error("invalid Truthcoin address")]
    TruthcoinParseAddress(#[from] truthcoin_dc_types::error::ParseAddress),
    #[error("amount does not fit in sats")]
    TruthcoinSats(#[from] truthcoin_dc_types::math::safe_math::SatoshiError),
    #[error("invalid trade")]
    TruthcoinTradeQuote(#[from] truthcoin_dc_types::math::trading::TradeQuoteError),
    #[error("market treasury must be positive")]
    TruthcoinTreasury,
    #[error("TX-PoW config is not enabled or not valid")]
    TruthcoinTxPow,
    #[error("{field} must be 32 bytes, got {len}")]
    HashLength { field: &'static str, len: usize },
    #[error("mnemonic must have 12 or 24 words, got {0}")]
    WordCount(u32),
    #[error("entropy must be 16 or 32 bytes, got {0}")]
    EntropyLength(usize),
}

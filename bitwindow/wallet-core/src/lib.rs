mod account_pow;
mod bitnames;
mod coinnews;
mod coinshift;
mod connect;
mod deposit;
mod error;
mod keys;
mod l1;
mod message;
mod network;
pub mod proto;
mod qr;
mod solana;
mod thunder;
mod truthcoin;

use std::error::Error as _;

use prost::Message as _;
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use wasm_bindgen::prelude::*;

pub use error::Error;
pub use network::Network;

/// Thunder and Coinshift addresses in a new `WalletView`.
pub const THUNDER_ADDRESS_COUNT: u32 = 1000;

fn js_error(err: Error) -> JsError {
    let mut message = err.to_string();
    let mut source = err.source();
    while let Some(cause) = source {
        message.push_str(": ");
        message.push_str(&cause.to_string());
        source = cause.source();
    }
    JsError::new(&message)
}

fn from_js<T: DeserializeOwned>(value: JsValue) -> Result<T, JsError> {
    serde_wasm_bindgen::from_value(value).map_err(|err| js_error(err.into()))
}

fn to_js<T: Serialize>(value: &T) -> Result<JsValue, JsError> {
    let serializer = serde_wasm_bindgen::Serializer::new()
        .serialize_large_number_types_as_bigints(true)
        .serialize_maps_as_objects(true);
    value
        .serialize(&serializer)
        .map_err(|err| js_error(err.into()))
}

/// A new BIP39 mnemonic of 12 or 24 English words.
#[wasm_bindgen(js_name = mnemonicGenerate)]
pub fn mnemonic_generate(words: u32) -> Result<String, JsError> {
    keys::mnemonic_generate(words).map_err(js_error)
}

/// The BIP39 English mnemonic of 16 or 32 entropy bytes.
#[wasm_bindgen(js_name = mnemonicFromEntropy)]
pub fn mnemonic_from_entropy(entropy: &[u8]) -> Result<String, JsError> {
    keys::mnemonic_from_entropy(entropy).map_err(js_error)
}

/// Throws if `mnemonic` is not a valid BIP39 English mnemonic.
#[wasm_bindgen(js_name = mnemonicValidate)]
pub fn mnemonic_validate(mnemonic: &str) -> Result<(), JsError> {
    keys::mnemonic_validate(mnemonic).map_err(js_error)
}

/// `WalletView` message bytes of a wallet with keys. `name` and `created_at` are empty.
#[wasm_bindgen(js_name = walletViewFromSeed)]
pub fn wallet_view_from_seed(
    mnemonic: &str,
    passphrase: &str,
    network: &str,
) -> Result<Vec<u8>, JsError> {
    let network = Network::parse(network).map_err(js_error)?;
    let view = keys::wallet_view_from_seed(mnemonic, passphrase, network, THUNDER_ADDRESS_COUNT)
        .map_err(js_error)?;
    Ok(view.encode_to_vec())
}

/// L1 addresses `start..start + count` of the receive or change chain.
/// Returns `{ index, address, scriptPubkey }[]`.
#[wasm_bindgen(js_name = l1Addresses)]
pub fn l1_addresses(view: &[u8], change: bool, start: u32, count: u32) -> Result<JsValue, JsError> {
    let account = keys::Account::from_view_bytes(view).map_err(js_error)?;
    to_js(&l1::addresses(&account, change, start, count).map_err(js_error)?)
}

/// The address and script type of an L1 output script on `network`.
/// Returns `{ address?, scriptType }`.
#[wasm_bindgen(js_name = l1OutputScript)]
pub fn l1_output_script(script_pubkey: &[u8], network: &str) -> Result<JsValue, JsError> {
    let network = Network::parse(network).map_err(js_error)?;
    to_js(&l1::output_script(network, script_pubkey))
}

/// A deposit of `buildL1Send`. `ctip` is `{ txid, vout, raw }` of the slot's current treasury output;
/// the deposit uses its OP_DRIVECHAIN opcode.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct DepositRequest {
    slot: u8,
    ctip: deposit::Ctip,
    destination: String,
    amount_sats: u64,
}

/// Unsigned L1 send. `utxos` is `{ txid, vout, valueSats, change, index, site? }[]`,
/// where `site` is the `{ origin, account }` of a site coin.
/// `deposits` is `{ slot, ctip, destination, amountSats }[]`; each pays a treasury output and its address
/// OP_RETURN first. `recipients` is `{ address, valueSats }[]`. `op_return` adds a 0-value OP_RETURN
/// output after the recipients. Returns `{ psbt, preview }`.
#[wasm_bindgen(js_name = buildL1Send)]
#[allow(clippy::too_many_arguments)]
pub fn build_l1_send(
    view: &[u8],
    utxos: JsValue,
    deposits: JsValue,
    recipients: JsValue,
    fee_rate_sat_vb: f64,
    change_index: u32,
    op_return: Option<Vec<u8>>,
) -> Result<JsValue, JsError> {
    let account = keys::Account::from_view_bytes(view).map_err(js_error)?;
    let utxos: Vec<l1::Utxo> = from_js(utxos)?;
    let requests: Vec<DepositRequest> = from_js(deposits)?;
    let recipients: Vec<l1::Recipient> = from_js(recipients)?;
    let deposits = requests
        .iter()
        .map(|r| {
            Ok(deposit::Deposit {
                treasury: deposit::Treasury::from_ctip(r.slot, &r.ctip)?,
                destination: &r.destination,
                amount_sats: r.amount_sats,
            })
        })
        .collect::<Result<Vec<_>, Error>>()
        .map_err(js_error)?;
    let built = deposit::build_send(
        &account,
        &utxos,
        &deposits,
        &recipients,
        fee_rate_sat_vb,
        change_index,
        op_return.as_deref(),
    )
    .map_err(js_error)?;
    to_js(&built)
}

/// Unsigned send of `data` in one OP_RETURN, with change last. `fee` is `{ rateSatVb }` or `{ sats }`.
/// Returns `{ psbt, preview }`.
#[wasm_bindgen(js_name = buildL1Data)]
pub fn build_l1_data(
    view: &[u8],
    utxos: JsValue,
    data: &[u8],
    fee: JsValue,
    change_index: u32,
) -> Result<JsValue, JsError> {
    let account = keys::Account::from_view_bytes(view).map_err(js_error)?;
    let utxos: Vec<l1::Utxo> = from_js(utxos)?;
    let fee: l1::Fee = from_js(fee)?;
    let built = l1::build_data(&account, &utxos, data, fee, change_index).map_err(js_error)?;
    to_js(&built)
}

/// `{ slot, destination, amountSats }` of a raw BIP300 deposit transaction, or undefined for any other transaction.
#[wasm_bindgen(js_name = parseDeposit)]
pub fn parse_deposit(raw: &[u8]) -> Result<JsValue, JsError> {
    match deposit::parse(raw).map_err(js_error)? {
        Some(parsed) => to_js(&parsed),
        None => Ok(JsValue::UNDEFINED),
    }
}

/// `{ size, modules }` of `text` as a QR code with no quiet zone. `modules` holds `size * size` bytes, row by row, 1 for dark.
#[wasm_bindgen(js_name = qrEncode)]
pub fn qr_encode(text: &str) -> Result<JsValue, JsError> {
    to_js(&qr::encode(text).map_err(js_error)?)
}

/// The text of the first QR code in a `width` x `height` RGBA frame, or undefined if no code in it decodes.
#[wasm_bindgen(js_name = qrDecode)]
pub fn qr_decode(rgba: &[u8], width: u32, height: u32) -> Result<Option<String>, JsError> {
    qr::decode(rgba, width, height).map_err(js_error)
}

/// Sign every input of `psbt` with the `WalletSeed` message bytes `seed`.
/// `prev_txs` holds the raw previous transaction of each input. Returns the raw transaction.
#[wasm_bindgen(js_name = signL1)]
pub fn sign_l1(psbt: &[u8], seed: &[u8], prev_txs: JsValue) -> Result<Vec<u8>, JsError> {
    let prev_txs: Vec<serde_bytes::ByteBuf> = from_js(prev_txs)?;
    let prev_txs: Vec<Vec<u8>> = prev_txs.into_iter().map(|tx| tx.into_vec()).collect();
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    l1::sign(psbt, &seed, &prev_txs).map_err(js_error)
}

/// The CoinNews author key and signature of a comment on item `parent` with TLV section `tlvs`,
/// by the `WalletSeed` message bytes `seed`. Returns `author_xpk(32) ‖ sig(64)`.
#[wasm_bindgen(js_name = coinNewsSignComment)]
pub fn coin_news_sign_comment(seed: &[u8], parent: &[u8], tlvs: &[u8]) -> Result<Vec<u8>, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let signed = coinnews::sign_comment(&seed, parent, tlvs).map_err(js_error)?;
    Ok([signed.author.as_slice(), signed.sig.as_slice()].concat())
}

/// BIP137 base64 signature of `message` by the L1 address at `change`/`index`.
#[wasm_bindgen(js_name = signMessage)]
pub fn sign_message(
    view: &[u8],
    seed: &[u8],
    change: bool,
    index: u32,
    message: &str,
) -> Result<String, JsError> {
    let account = keys::Account::from_view_bytes(view).map_err(js_error)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    message::sign(&account, &seed, change, index, message).map_err(js_error)
}

/// BIP322 "simple" signature of `message` by the L1 address at `change`/`index`, with the `smp` prefix.
#[wasm_bindgen(js_name = signMessageBip322)]
pub fn sign_message_bip322(
    view: &[u8],
    seed: &[u8],
    change: bool,
    index: u32,
    message: &str,
) -> Result<String, JsError> {
    let account = keys::Account::from_view_bytes(view).map_err(js_error)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    connect::bip322_sign(&account, &seed, change, index, message).map_err(js_error)
}

/// The x-only SLIP-13 site key of `origin`, by the `WalletSeed` message bytes `seed`.
#[wasm_bindgen(js_name = connectSiteKey)]
pub fn connect_site_key(seed: &[u8], origin: &str) -> Result<Vec<u8>, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    Ok(connect::site_identity_key(&seed, origin)
        .map_err(js_error)?
        .to_vec())
}

/// The L1 account `[fingerprint/path]xpub` of the site at `origin`. Throws if `seed` is not the seed of `view`.
#[wasm_bindgen(js_name = connectSiteAccount)]
pub fn connect_site_account(view: &[u8], seed: &[u8], origin: &str) -> Result<String, JsError> {
    let wallet = keys::Account::from_view_bytes(view).map_err(js_error)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    Ok(connect::site_account_from_seed(&wallet, &seed, origin)
        .map_err(js_error)?
        .xpub_with_origin())
}

/// L1 payment addresses `start..start + count` of the site at `origin`, from its
/// `connectSiteAccount` string. Returns `{ index, address, scriptPubkey }[]`.
#[wasm_bindgen(js_name = connectL1Addresses)]
pub fn connect_l1_addresses(
    view: &[u8],
    origin: &str,
    account: &str,
    start: u32,
    count: u32,
) -> Result<JsValue, JsError> {
    let wallet = keys::Account::from_view_bytes(view).map_err(js_error)?;
    let site = connect::site_account(&wallet, origin, account).map_err(js_error)?;
    to_js(&l1::addresses(&site, false, start, count).map_err(js_error)?)
}

/// 20-byte addresses `start..start + count` of the site at `origin` on `chain`: "thunder",
/// "bitnames" or "truthcoin". Throws if the sidechain `slot` is not from 0 to 255.
#[wasm_bindgen(js_name = connectSidechainAddresses)]
pub fn connect_sidechain_addresses(
    seed: &[u8],
    origin: &str,
    start: u32,
    count: u32,
    slot: u32,
    chain: &str,
) -> Result<JsValue, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let addresses: Vec<_> = connect::sidechain_addresses(&seed, origin, start, count, slot, chain)
        .map_err(js_error)?
        .into_iter()
        .map(|address| serde_bytes::ByteBuf::from(address.to_vec()))
        .collect();
    to_js(&addresses)
}

/// BIP322 "simple" signature of `message` by L1 payment address `index` of the site at `origin`,
/// with the `smp` prefix.
#[wasm_bindgen(js_name = signSiteMessageBip322)]
pub fn sign_site_message_bip322(
    view: &[u8],
    seed: &[u8],
    origin: &str,
    index: u32,
    message: &str,
) -> Result<String, JsError> {
    let wallet = keys::Account::from_view_bytes(view).map_err(js_error)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    connect::bip322_sign_site(&wallet, &seed, origin, index, message).map_err(js_error)
}

/// The BIP340 signature of sign-in `text` by the site key of `origin`.
#[wasm_bindgen(js_name = connectSignIn)]
pub fn connect_sign_in(seed: &[u8], origin: &str, text: &str) -> Result<Vec<u8>, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    Ok(connect::sign_in(&seed, origin, text)
        .map_err(js_error)?
        .to_vec())
}

/// Signed Thunder transfer. `utxos` is
/// `{ outpoint, address, valueSats, addressIndex, siteOrigin?, siteSlot? }[]`,
/// `recipients` is `{ address, valueSats }[]`. Returns the `submit_transaction` argument as JSON bytes.
#[wasm_bindgen(js_name = thunderTransfer)]
pub fn thunder_transfer(
    seed: &[u8],
    utxos: JsValue,
    recipients: JsValue,
    fee_sats: u64,
    change_address: &[u8],
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<thunder::Utxo> = from_js(utxos)?;
    let recipients: Vec<thunder::Recipient> = from_js(recipients)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = thunder::transfer(&seed, &utxos, &recipients, fee_sats, change_address)
        .map_err(js_error)?;
    serde_json::to_vec(&tx).map_err(|err| js_error(err.into()))
}

/// Signed Thunder withdrawal to an L1 address on `network`. `withdrawal` is
/// `{ mainchainAddress, amountSats, feeSats, mainchainFeeSats, changeAddress }`.
/// Returns the `submit_transaction` argument as JSON bytes.
#[wasm_bindgen(js_name = thunderWithdrawal)]
pub fn thunder_withdrawal(
    seed: &[u8],
    network: &str,
    utxos: JsValue,
    withdrawal: JsValue,
) -> Result<Vec<u8>, JsError> {
    let network = Network::parse(network).map_err(js_error)?;
    let utxos: Vec<thunder::Utxo> = from_js(utxos)?;
    let withdrawal: thunder::Withdrawal = from_js(withdrawal)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = thunder::withdrawal(&seed, network, &utxos, &withdrawal).map_err(js_error)?;
    serde_json::to_vec(&tx).map_err(|err| js_error(err.into()))
}

/// Deposit form `s9_<base58>_<checksum>` of 20 Thunder address bytes.
#[wasm_bindgen(js_name = thunderDepositAddress)]
pub fn thunder_deposit_address(address: &[u8]) -> Result<String, JsError> {
    thunder::deposit_address(address).map_err(js_error)
}

/// 20 address bytes of a base58 or deposit-form Thunder address.
#[wasm_bindgen(js_name = parseThunderAddress)]
pub fn parse_thunder_address(address: &str) -> Result<Vec<u8>, JsError> {
    Ok(thunder::parse_address(address)
        .map_err(js_error)?
        .0
        .to_vec())
}

fn truthcoin_json(tx: &impl Serialize) -> Result<Vec<u8>, JsError> {
    serde_json::to_vec(tx).map_err(|err| js_error(err.into()))
}

/// 32-byte Solana address of a `WalletSeed` message at m/44'/501'/0'/0'.
#[wasm_bindgen(js_name = solanaAddress)]
pub fn solana_address(seed: &[u8]) -> Result<Vec<u8>, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    Ok(solana::address(&seed).to_vec())
}

/// 64-byte ed25519 signature of `message` by the Solana key of a `WalletSeed` message.
#[wasm_bindgen(js_name = solanaSign)]
pub fn solana_sign(seed: &[u8], message: &[u8]) -> Result<Vec<u8>, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    Ok(solana::sign(&seed, message).to_vec())
}

/// Base58 text of a 32-byte Solana address.
#[wasm_bindgen(js_name = solanaAddressText)]
pub fn solana_address_text(address: &[u8]) -> Result<String, JsError> {
    solana::address_text(address).map_err(js_error)
}

/// 20-byte Truthcoin addresses of node wallet key indexes `start..start + count`.
/// Key index 0 is the voter address; `get_new_address` starts at 1.
#[wasm_bindgen(js_name = truthcoinAddresses)]
pub fn truthcoin_addresses(seed: &[u8], start: u32, count: u32) -> Result<JsValue, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let end = start
        .checked_add(count)
        .ok_or_else(|| js_error(Error::AddressRange))?;
    let addresses = (start..end)
        .map(|key_index| {
            let address = truthcoin::address(&seed, key_index)?;
            Ok(serde_bytes::ByteBuf::from(address.0.to_vec()))
        })
        .collect::<Result<Vec<_>, Error>>()
        .map_err(js_error)?;
    to_js(&addresses)
}

/// Deposit form `s13_<base58>_<checksum>` of 20 Truthcoin address bytes.
#[wasm_bindgen(js_name = truthcoinDepositAddress)]
pub fn truthcoin_deposit_address(address: &[u8]) -> Result<String, JsError> {
    truthcoin::deposit_address(address).map_err(js_error)
}

/// 20 address bytes of a base58 or deposit-form Truthcoin address.
#[wasm_bindgen(js_name = parseTruthcoinAddress)]
pub fn parse_truthcoin_address(address: &str) -> Result<Vec<u8>, JsError> {
    Ok(truthcoin::parse_address(address)
        .map_err(js_error)?
        .0
        .to_vec())
}

/// Signed Truthcoin transfer at `fee_rate` sat/byte. `utxos` is
/// `{ outpoint, address, valueSats, keyIndex }[]`, spent in order until they pay;
/// `recipients` is `{ address, valueSats }[]`. Returns the `submit_transaction` argument as JSON bytes.
#[wasm_bindgen(js_name = truthcoinTransfer)]
pub fn truthcoin_transfer(
    seed: &[u8],
    utxos: JsValue,
    recipients: JsValue,
    fee_rate: u64,
    change_address: &[u8],
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let recipients: Vec<truthcoin::Recipient> = from_js(recipients)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = truthcoin::transfer(&seed, &utxos, &recipients, fee_rate, change_address)
        .map_err(js_error)?;
    truthcoin_json(&tx)
}

/// Miner fee in sats of a Truthcoin transfer of `amount_sats` to `address`, with no seed.
#[wasm_bindgen(js_name = truthcoinTransferFee)]
pub fn truthcoin_transfer_fee(
    utxos: JsValue,
    address: &[u8],
    amount_sats: u64,
    fee_rate: u64,
    change_address: &[u8],
) -> Result<u64, JsError> {
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let recipient = truthcoin::Recipient {
        address: address.to_vec(),
        value_sats: amount_sats,
    };
    truthcoin::transfer_fee(&utxos, recipient, fee_rate, change_address).map_err(js_error)
}

/// Signed Truthcoin withdrawal to an L1 address on `network`. `withdrawal` is
/// `{ mainchainAddress, amountSats, mainchainFeeSats, feeRate, changeAddress }`.
#[wasm_bindgen(js_name = truthcoinWithdrawal)]
pub fn truthcoin_withdrawal(
    seed: &[u8],
    network: &str,
    utxos: JsValue,
    withdrawal: JsValue,
) -> Result<Vec<u8>, JsError> {
    let network = Network::parse(network).map_err(js_error)?;
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let withdrawal: truthcoin::Withdrawal = from_js(withdrawal)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = truthcoin::withdrawal(&seed, network, &utxos, &withdrawal).map_err(js_error)?;
    truthcoin_json(&tx)
}

/// LMSR cost of moving a market's `shares` by `legs` (`{ outcomeIndex, shares }[]`).
/// Returns `{ buyCostSats, sellGrossSats, feeSats, netCostSats, newShares }`.
#[wasm_bindgen(js_name = truthcoinTradeQuote)]
pub fn truthcoin_trade_quote(
    shares: Vec<i64>,
    beta: f64,
    trading_fee: f64,
    legs: JsValue,
) -> Result<JsValue, JsError> {
    let legs: Vec<truthcoin::Leg> = from_js(legs)?;
    to_js(&truthcoin::trade_quote(&shares, beta, trading_fee, &legs).map_err(js_error)?)
}

/// First counter in `start..start + count` that solves the account challenge, or undefined.
/// `challenge` is `{ nonce, difficultyBits, memoryKib, iterations, parallelism, hashBytes }`.
/// Run it in a Web Worker.
#[wasm_bindgen(js_name = accountPowCounter)]
pub fn account_pow_counter(
    challenge: JsValue,
    start: u64,
    count: u64,
) -> Result<Option<u64>, JsError> {
    let challenge: account_pow::AccountChallenge = from_js(challenge)?;
    account_pow::account_pow_counter(&challenge, start, count).map_err(js_error)
}

/// First TX-PoW nonce in `start..start + count` for `trade`, or undefined. `pow` is
/// `{ hashSelector, ordering, difficulty }` of the market. Run it in a Web Worker.
#[wasm_bindgen(js_name = truthcoinTradePowNonce)]
pub fn truthcoin_trade_pow_nonce(
    trade: JsValue,
    pow: JsValue,
    start: u64,
    count: u64,
) -> Result<Option<u64>, JsError> {
    let trade: truthcoin::Trade = from_js(trade)?;
    let pow: truthcoin::TxPow = from_js(pow)?;
    truthcoin::trade_pow_nonce(&trade, pow, start, count).map_err(js_error)
}

/// Signed Truthcoin trade. `trade` is
/// `{ marketId, legs, trader, maxCost, prevBlockHash, txPowNonce? }`. A sell needs
/// `traderKeyIndex` when no input belongs to the trader.
#[wasm_bindgen(js_name = truthcoinTrade)]
pub fn truthcoin_trade(
    seed: &[u8],
    utxos: JsValue,
    trade: JsValue,
    trader_key_index: Option<u32>,
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let trade: truthcoin::Trade = from_js(trade)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let actor = trader_key_index.map(|key_index| truthcoin::Actor { key_index });
    let tx = truthcoin::trade(&seed, &utxos, &trade, actor).map_err(js_error)?;
    truthcoin_json(&tx)
}

/// Signed buy as `{ split, trade }` or `{ coin, trade }`, with the JSON bytes of each
/// transaction. `split` pays the exact input of `trade` to the key `traderKeyIndex` at `feeRate`,
/// with its change to `changeAddress`: broadcast it first. `coin` is the index in `utxos` of the
/// coin that holds that input already.
#[wasm_bindgen(js_name = truthcoinBuy)]
pub fn truthcoin_buy(
    seed: &[u8],
    utxos: JsValue,
    trade: JsValue,
    trader_key_index: u32,
    fee_rate: u64,
    change_address: &[u8],
) -> Result<JsValue, JsError> {
    #[derive(Serialize)]
    #[serde(untagged)]
    enum SignedBuy {
        Split {
            #[serde(with = "serde_bytes")]
            split: Vec<u8>,
            #[serde(with = "serde_bytes")]
            trade: Vec<u8>,
        },
        Exact {
            coin: u32,
            #[serde(with = "serde_bytes")]
            trade: Vec<u8>,
        },
    }
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let trade: truthcoin::Trade = from_js(trade)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let buy = truthcoin::buy(
        &seed,
        &utxos,
        &trade,
        trader_key_index,
        fee_rate,
        change_address,
    )
    .map_err(js_error)?;
    to_js(&match buy {
        truthcoin::Buy::Split { split, trade } => SignedBuy::Split {
            split: truthcoin_json(&split)?,
            trade: truthcoin_json(&trade)?,
        },
        truthcoin::Buy::Exact { coin, trade } => SignedBuy::Exact {
            coin: coin as u32,
            trade: truthcoin_json(&trade)?,
        },
    })
}

/// Miner fees `{ tradeFeeSats, splitFeeSats }` of the buy that `truthcoinBuy` signs with the
/// same `utxos`, `trade` and `feeRate`. It needs no seed.
#[wasm_bindgen(js_name = truthcoinBuyFees)]
pub fn truthcoin_buy_fees(
    utxos: JsValue,
    trade: JsValue,
    fee_rate: u64,
) -> Result<JsValue, JsError> {
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let trade: truthcoin::Trade = from_js(trade)?;
    to_js(&truthcoin::buy_fees(&utxos, &trade, fee_rate).map_err(js_error)?)
}

/// The least change that the node pays at the block that settles a trade, or undefined for a
/// transaction that is no trade. `get_transaction_json` is the `get_transaction` result of the
/// node, `{ tx, block_hash }`. `coins` are the `{ address, valueSats }` outputs that it spends.
#[wasm_bindgen(js_name = truthcoinTradeChange)]
pub fn truthcoin_trade_change(
    get_transaction_json: &str,
    coins: JsValue,
) -> Result<Option<u64>, JsError> {
    #[derive(serde::Deserialize)]
    struct Fetched {
        tx: truthcoin_dc_types::Transaction,
    }
    let fetched: Fetched =
        serde_json::from_str(get_transaction_json).map_err(|err| js_error(err.into()))?;
    let coins: Vec<truthcoin::SpentCoin> = from_js(coins)?;
    truthcoin::trade_change(&fetched.tx, &coins).map_err(js_error)
}

/// Signed amplify beta. `amplify` is `{ marketId, amountSats, marketAuthor }`.
#[wasm_bindgen(js_name = truthcoinAmplifyBeta)]
pub fn truthcoin_amplify_beta(
    seed: &[u8],
    utxos: JsValue,
    amplify: JsValue,
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let amplify: truthcoin::AmplifyBeta = from_js(amplify)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = truthcoin::amplify_beta(&seed, &utxos, &amplify).map_err(js_error)?;
    truthcoin_json(&tx)
}

/// Signed sealed ballot. `ballot` is `{ voterKeyIndex, votingPeriod, votes: { decisionId, value }[] }`.
/// Returns `{ transaction, salt }` as JSON bytes. Keep the salt for the reveal.
#[wasm_bindgen(js_name = truthcoinSealBallot)]
pub fn truthcoin_seal_ballot(
    seed: &[u8],
    utxos: JsValue,
    ballot: JsValue,
    fee_rate: u64,
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let ballot: truthcoin::Ballot = from_js(ballot)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let sealed = truthcoin::seal_ballot(&seed, &utxos, &ballot, fee_rate).map_err(js_error)?;
    truthcoin_json(&sealed)
}

/// Signed reveal of the ballot that `truthcoinSealBallot` sealed with `salt`.
#[wasm_bindgen(js_name = truthcoinRevealBallot)]
pub fn truthcoin_reveal_ballot(
    seed: &[u8],
    utxos: JsValue,
    ballot: JsValue,
    salt: &[u8],
    fee_rate: u64,
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let ballot: truthcoin::Ballot = from_js(ballot)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = truthcoin::reveal_ballot(&seed, &utxos, &ballot, salt, fee_rate).map_err(js_error)?;
    truthcoin_json(&tx)
}

/// Signed votecoin transfer. `transfer` is `{ senderKeyIndex, dest, amount }`, in votecoin units.
#[wasm_bindgen(js_name = truthcoinTransferVotecoin)]
pub fn truthcoin_transfer_votecoin(
    seed: &[u8],
    utxos: JsValue,
    transfer: JsValue,
    fee_rate: u64,
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let transfer: truthcoin::VotecoinTransfer = from_js(transfer)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = truthcoin::transfer_votecoin(&seed, &utxos, &transfer, fee_rate).map_err(js_error)?;
    truthcoin_json(&tx)
}

/// Signed decision claim. `claim` is `{ claims, listingFees, feeRate, changeAddress }`;
/// `claims` is a node `ClaimDecisionPayload`, `listingFees` maps a period to its sats.
#[wasm_bindgen(js_name = truthcoinClaimDecision)]
pub fn truthcoin_claim_decision(
    seed: &[u8],
    utxos: JsValue,
    claim: JsValue,
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let claim: truthcoin::DecisionClaim = from_js(claim)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = truthcoin::claim_decision(&seed, &utxos, &claim).map_err(js_error)?;
    truthcoin_json(&tx)
}

/// Signed market creation, with any `newClaims` inline. Returns `{ transaction, marketId }` as JSON bytes.
#[wasm_bindgen(js_name = truthcoinCreateMarket)]
pub fn truthcoin_create_market(
    seed: &[u8],
    utxos: JsValue,
    create: JsValue,
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<truthcoin::Utxo> = from_js(utxos)?;
    let create: truthcoin::CreateMarket = from_js(create)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let created = truthcoin::create_market(&seed, &utxos, &create).map_err(js_error)?;
    truthcoin_json(&created)
}

fn coinshift_json(tx: &impl Serialize) -> Result<Vec<u8>, JsError> {
    serde_json::to_vec(tx).map_err(|err| js_error(err.into()))
}

/// 20-byte Coinshift addresses at positions `start..start + count` of `WalletView.coinshift_addresses`.
#[wasm_bindgen(js_name = coinshiftAddresses)]
pub fn coinshift_addresses(seed: &[u8], start: u32, count: u32) -> Result<JsValue, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let end = start
        .checked_add(count)
        .ok_or_else(|| js_error(Error::AddressRange))?;
    let addresses = (start..end)
        .map(|position| {
            let address = coinshift::address(&seed, position)?;
            Ok(serde_bytes::ByteBuf::from(address.0.to_vec()))
        })
        .collect::<Result<Vec<_>, Error>>()
        .map_err(js_error)?;
    to_js(&addresses)
}

/// Deposit form `s15_<base58>_<checksum>` of 20 Coinshift address bytes.
#[wasm_bindgen(js_name = coinshiftDepositAddress)]
pub fn coinshift_deposit_address(address: &[u8]) -> Result<String, JsError> {
    coinshift::deposit_address(address).map_err(js_error)
}

/// 20 address bytes of a base58 or deposit-form Coinshift address.
#[wasm_bindgen(js_name = parseCoinshiftAddress)]
pub fn parse_coinshift_address(address: &str) -> Result<Vec<u8>, JsError> {
    Ok(coinshift::parse_address(address)
        .map_err(js_error)?
        .0
        .to_vec())
}

/// Data of the OP_RETURN output that an L1 payment needs to claim `swap_id` for `claimer`.
#[wasm_bindgen(js_name = coinshiftPaymentCommitment)]
pub fn coinshift_payment_commitment(swap_id: &[u8], claimer: &[u8]) -> Result<Vec<u8>, JsError> {
    coinshift::payment_commitment(swap_id, claimer).map_err(js_error)
}

/// Signed Coinshift transfer. `utxos` is `{ outpoint, address, valueSats, addressIndex }[]`,
/// `recipients` is `{ address, valueSats }[]`. Returns the `submit_transaction` argument as JSON bytes.
#[wasm_bindgen(js_name = coinshiftTransfer)]
pub fn coinshift_transfer(
    seed: &[u8],
    utxos: JsValue,
    recipients: JsValue,
    fee_sats: u64,
    change_address: &[u8],
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<coinshift::Utxo> = from_js(utxos)?;
    let recipients: Vec<coinshift::Recipient> = from_js(recipients)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = coinshift::transfer(&seed, &utxos, &recipients, fee_sats, change_address)
        .map_err(js_error)?;
    coinshift_json(&tx)
}

/// Signed Coinshift withdrawal to an L1 address on `network`. `withdrawal` is
/// `{ mainchainAddress, amountSats, feeSats, mainchainFeeSats, changeAddress }`.
#[wasm_bindgen(js_name = coinshiftWithdrawal)]
pub fn coinshift_withdrawal(
    seed: &[u8],
    network: &str,
    utxos: JsValue,
    withdrawal: JsValue,
) -> Result<Vec<u8>, JsError> {
    let network = Network::parse(network).map_err(js_error)?;
    let utxos: Vec<coinshift::Utxo> = from_js(utxos)?;
    let withdrawal: coinshift::Withdrawal = from_js(withdrawal)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = coinshift::withdrawal(&seed, network, &utxos, &withdrawal).map_err(js_error)?;
    coinshift_json(&tx)
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct CreatedSwapJs {
    #[serde(with = "serde_bytes")]
    swap_id: Vec<u8>,
    #[serde(with = "serde_bytes")]
    transaction: Vec<u8>,
}

/// Signed open swap. `swap` is `{ l1RecipientAddress, l1AmountSats, l2AmountSats,
/// requiredConfirmations?, feeSats, changeAddress }`. Returns `{ swapId, transaction }`;
/// `transaction` holds the `submit_transaction` argument as JSON bytes.
#[wasm_bindgen(js_name = coinshiftSwapCreate)]
pub fn coinshift_swap_create(
    seed: &[u8],
    network: &str,
    utxos: JsValue,
    swap: JsValue,
) -> Result<JsValue, JsError> {
    let network = Network::parse(network).map_err(js_error)?;
    let utxos: Vec<coinshift::Utxo> = from_js(utxos)?;
    let swap: coinshift::SwapCreate = from_js(swap)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let created = coinshift::swap_create(&seed, network, &utxos, &swap).map_err(js_error)?;
    to_js(&CreatedSwapJs {
        swap_id: created.swap_id.0.to_vec(),
        transaction: coinshift_json(&created.transaction)?,
    })
}

/// Signed reservation of an open swap. `accept` is `{ swapId, claimer, feeSats, changeAddress }`.
#[wasm_bindgen(js_name = coinshiftSwapAccept)]
pub fn coinshift_swap_accept(
    seed: &[u8],
    utxos: JsValue,
    accept: JsValue,
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<coinshift::Utxo> = from_js(utxos)?;
    let accept: coinshift::SwapAccept = from_js(accept)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = coinshift::swap_accept(&seed, &utxos, &accept).map_err(js_error)?;
    coinshift_json(&tx)
}

/// Signed claim of a swap escrow. `escrow` is `{ outpoint, address, valueSats, swapId }[]`,
/// `claim` is `{ swapId, claimer, claimerAddressIndex, merkleBlock, rawTx }`.
#[wasm_bindgen(js_name = coinshiftSwapClaim)]
pub fn coinshift_swap_claim(
    seed: &[u8],
    escrow: JsValue,
    claim: JsValue,
) -> Result<Vec<u8>, JsError> {
    let escrow: Vec<coinshift::EscrowUtxo> = from_js(escrow)?;
    let claim: coinshift::SwapClaim = from_js(claim)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = coinshift::swap_claim(&seed, &escrow, &claim).map_err(js_error)?;
    coinshift_json(&tx)
}

/// Signed cancel of an open swap that nobody reserved. `escrow` is each SwapPending output
/// of the swap, `cancel` is `{ swapId, creatorAddressIndex, feeSats, refundAddress }`.
#[wasm_bindgen(js_name = coinshiftSwapCancel)]
pub fn coinshift_swap_cancel(
    seed: &[u8],
    escrow: JsValue,
    cancel: JsValue,
) -> Result<Vec<u8>, JsError> {
    let escrow: Vec<coinshift::EscrowUtxo> = from_js(escrow)?;
    let cancel: coinshift::SwapCancel = from_js(cancel)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = coinshift::swap_cancel(&seed, &escrow, &cancel).map_err(js_error)?;
    coinshift_json(&tx)
}

fn bitnames_json(tx: &impl Serialize) -> Result<Vec<u8>, JsError> {
    serde_json::to_vec(tx).map_err(|err| js_error(err.into()))
}

/// 20-byte BitNames addresses of transaction keys `start..start + count`.
#[wasm_bindgen(js_name = bitnamesAddresses)]
pub fn bitnames_addresses(seed: &[u8], start: u32, count: u32) -> Result<JsValue, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let end = start
        .checked_add(count)
        .ok_or_else(|| js_error(Error::AddressRange))?;
    let addresses = (start..end)
        .map(|index| {
            let address = bitnames::address(&seed, index)?;
            Ok(serde_bytes::ByteBuf::from(address.0.to_vec()))
        })
        .collect::<Result<Vec<_>, Error>>()
        .map_err(js_error)?;
    to_js(&addresses)
}

/// Deposit form `s2_<base58>_<checksum>` of 20 BitNames address bytes.
#[wasm_bindgen(js_name = bitnamesDepositAddress)]
pub fn bitnames_deposit_address(address: &[u8]) -> Result<String, JsError> {
    bitnames::deposit_address(address).map_err(js_error)
}

/// 20 address bytes of a base58 or deposit-form BitNames address.
#[wasm_bindgen(js_name = parseBitnamesAddress)]
pub fn parse_bitnames_address(address: &str) -> Result<Vec<u8>, JsError> {
    Ok(bitnames::parse_address(address)
        .map_err(js_error)?
        .0
        .to_vec())
}

/// 32-byte hash of a plaintext name.
#[wasm_bindgen(js_name = bitnamesNameHash)]
pub fn bitnames_name_hash(name: &str) -> Result<Vec<u8>, JsError> {
    Ok(bitnames::name_hash(name).map_err(js_error)?.to_vec())
}

/// 64-byte encryption xpubkey of transaction key `key_index`.
#[wasm_bindgen(js_name = bitnamesEncryptionXpubkey)]
pub fn bitnames_encryption_xpubkey(seed: &[u8], key_index: u32) -> Result<Vec<u8>, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    Ok(bitnames::encryption_xpubkey(&seed, key_index)
        .map_err(js_error)?
        .to_vec())
}

/// Signed BitNames transfer. `utxos` is
/// `{ outpoint, address, valueSats, keyIndex, siteOrigin?, siteSlot? }[]`,
/// `recipients` is `{ address, valueSats, memo? }[]`. Returns the `submit_transaction` argument as JSON bytes.
#[wasm_bindgen(js_name = bitnamesTransfer)]
pub fn bitnames_transfer(
    seed: &[u8],
    utxos: JsValue,
    recipients: JsValue,
    fee_sats: u64,
    change_address: &[u8],
) -> Result<Vec<u8>, JsError> {
    let utxos: Vec<bitnames::Utxo> = from_js(utxos)?;
    let recipients: Vec<bitnames::Recipient> = from_js(recipients)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = bitnames::transfer(&seed, &utxos, &recipients, fee_sats, change_address)
        .map_err(js_error)?;
    bitnames_json(&tx)
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct ClaimedJs {
    #[serde(with = "serde_bytes")]
    name_hash: Vec<u8>,
    #[serde(with = "serde_bytes")]
    reservation_txid: Vec<u8>,
    #[serde(with = "serde_bytes")]
    reservation: Vec<u8>,
    #[serde(with = "serde_bytes")]
    registration_txid: Vec<u8>,
    #[serde(with = "serde_bytes")]
    registration: Vec<u8>,
}

/// A signed reservation and the signed registration that spends it. `claim` is
/// `{ name, keyIndex, feeSats }`. Returns `{ nameHash, reservationTxid, reservation,
/// registrationTxid, registration }`, each transaction as JSON bytes.
#[wasm_bindgen(js_name = bitnamesClaim)]
pub fn bitnames_claim(seed: &[u8], utxos: JsValue, claim: JsValue) -> Result<JsValue, JsError> {
    let utxos: Vec<bitnames::Utxo> = from_js(utxos)?;
    let claim: bitnames::Claim = from_js(claim)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let claimed = bitnames::claim(&seed, &utxos, &claim).map_err(js_error)?;
    to_js(&ClaimedJs {
        name_hash: claimed.name_hash.to_vec(),
        reservation_txid: claimed.reservation.transaction.txid().0.to_vec(),
        reservation: bitnames_json(&claimed.reservation)?,
        registration_txid: claimed.registration.transaction.txid().0.to_vec(),
        registration: bitnames_json(&claimed.registration)?,
    })
}

/// Signed update of the data of a name. `nameUtxo` is `{ outpoint, address, keyIndex }`,
/// `data` holds `"retain"`, `"delete"` or `{ set: value }` for each field.
#[wasm_bindgen(js_name = bitnamesUpdate)]
pub fn bitnames_update(
    seed: &[u8],
    name_utxo: JsValue,
    utxos: JsValue,
    data: JsValue,
    fee_sats: u64,
    change_address: &[u8],
) -> Result<Vec<u8>, JsError> {
    let name_utxo: bitnames::NameUtxo = from_js(name_utxo)?;
    let utxos: Vec<bitnames::Utxo> = from_js(utxos)?;
    let data: bitnames::DataUpdate = from_js(data)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = bitnames::update(&seed, &name_utxo, &utxos, data, fee_sats, change_address)
        .map_err(js_error)?;
    bitnames_json(&tx)
}

/// ECIES ciphertext of `plaintext` for a 64-byte encryption xpubkey.
#[wasm_bindgen(js_name = bitnamesEncrypt)]
pub fn bitnames_encrypt(recipient_xpubkey: &[u8], plaintext: &[u8]) -> Result<Vec<u8>, JsError> {
    bitnames::encrypt(recipient_xpubkey, plaintext).map_err(js_error)
}

/// Plaintext of an ECIES ciphertext for the encryption key of `key_index`.
#[wasm_bindgen(js_name = bitnamesDecrypt)]
pub fn bitnames_decrypt(
    seed: &[u8],
    key_index: u32,
    ciphertext: &[u8],
) -> Result<Vec<u8>, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    bitnames::decrypt(&seed, key_index, ciphertext).map_err(js_error)
}

/// 32-byte encryption secrets of transaction keys `start..start + count`. They decrypt messages and cannot spend.
#[wasm_bindgen(js_name = bitnamesEncryptionSecrets)]
pub fn bitnames_encryption_secrets(
    seed: &[u8],
    start: u32,
    count: u32,
) -> Result<JsValue, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let end = start
        .checked_add(count)
        .ok_or_else(|| js_error(Error::AddressRange))?;
    let secrets = (start..end)
        .map(|index| {
            let secret = bitnames::encryption_secret(&seed, index)?;
            Ok(serde_bytes::ByteBuf::from(secret.to_vec()))
        })
        .collect::<Result<Vec<_>, Error>>()
        .map_err(js_error)?;
    to_js(&secrets)
}

/// Plaintext of an ECIES ciphertext for a secret from `bitnamesEncryptionSecrets`.
#[wasm_bindgen(js_name = bitnamesDecryptWith)]
pub fn bitnames_decrypt_with(secret: &[u8], ciphertext: &[u8]) -> Result<Vec<u8>, JsError> {
    bitnames::decrypt_with(secret, ciphertext).map_err(js_error)
}

/// `{ keyIndex, key }[]`: the 32-byte BitNames signing keys of `key_indexes`.
#[wasm_bindgen(js_name = bitnamesSigningKeys)]
pub fn bitnames_signing_keys(seed: &[u8], key_indexes: Vec<u32>) -> Result<JsValue, JsError> {
    #[derive(Serialize)]
    #[serde(rename_all = "camelCase")]
    struct IndexedKeyJs {
        key_index: u32,
        #[serde(with = "serde_bytes")]
        key: Vec<u8>,
    }
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let keys = bitnames::signing_keys(&seed, &key_indexes).map_err(js_error)?;
    to_js(
        &keys
            .into_iter()
            .map(|(key_index, key)| IndexedKeyJs { key_index, key })
            .collect::<Vec<_>>(),
    )
}

/// Signed BitNames transfer from the signing keys of `bitnamesSigningKeys`, with no seed.
#[wasm_bindgen(js_name = bitnamesTransferWithKeys)]
pub fn bitnames_transfer_with_keys(
    signing_keys: JsValue,
    utxos: JsValue,
    recipients: JsValue,
    fee_sats: u64,
    change_address: &[u8],
) -> Result<Vec<u8>, JsError> {
    let signing_keys = bitnames::SigningKeys(from_js(signing_keys)?);
    let utxos: Vec<bitnames::Utxo> = from_js(utxos)?;
    let recipients: Vec<bitnames::Recipient> = from_js(recipients)?;
    let tx = bitnames::transfer(&signing_keys, &utxos, &recipients, fee_sats, change_address)
        .map_err(js_error)?;
    bitnames_json(&tx)
}

/// JSON `{ verifying_key, signature }` of `msg`, signed with a key of `bitnamesSigningKeys`.
#[wasm_bindgen(js_name = bitnamesSignMessageWithKeys)]
pub fn bitnames_sign_message_with_keys(
    signing_keys: JsValue,
    key_index: u32,
    msg: &str,
) -> Result<Vec<u8>, JsError> {
    let signing_keys = bitnames::SigningKeys(from_js(signing_keys)?);
    bitnames::sign_message(&signing_keys, key_index, msg).map_err(js_error)
}

/// JSON `{ verifying_key, signature }` of `msg`, signed with transaction key `key_index`.
#[wasm_bindgen(js_name = bitnamesSignMessage)]
pub fn bitnames_sign_message(seed: &[u8], key_index: u32, msg: &str) -> Result<Vec<u8>, JsError> {
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    bitnames::sign_message(&seed, key_index, msg).map_err(js_error)
}

/// 20 address bytes of the key that signed `msg`, for the JSON `{ verifying_key, signature }`.
#[wasm_bindgen(js_name = bitnamesVerifyMessage)]
pub fn bitnames_verify_message(auth: &[u8], msg: &str) -> Result<Vec<u8>, JsError> {
    Ok(bitnames::verify_message(auth, msg)
        .map_err(js_error)?
        .0
        .to_vec())
}

/// Signed BitNames withdrawal to an L1 address on `network`. `withdrawal` is
/// `{ mainchainAddress, amountSats, feeSats, mainchainFeeSats, changeAddress }`.
#[wasm_bindgen(js_name = bitnamesWithdrawal)]
pub fn bitnames_withdrawal(
    seed: &[u8],
    network: &str,
    utxos: JsValue,
    withdrawal: JsValue,
) -> Result<Vec<u8>, JsError> {
    let network = Network::parse(network).map_err(js_error)?;
    let utxos: Vec<bitnames::Utxo> = from_js(utxos)?;
    let withdrawal: bitnames::Withdrawal = from_js(withdrawal)?;
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    let tx = bitnames::withdrawal(&seed, network, &utxos, &withdrawal).map_err(js_error)?;
    bitnames_json(&tx)
}

#[cfg(all(test, not(target_arch = "wasm32")))]
mod tests;

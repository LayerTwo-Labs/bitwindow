mod deposit;
mod error;
mod keys;
mod l1;
mod message;
mod network;
pub mod proto;
mod thunder;

use std::error::Error as _;

use prost::Message as _;
use serde::{Serialize, de::DeserializeOwned};
use wasm_bindgen::prelude::*;

pub use error::Error;
pub use network::Network;

/// Thunder addresses in a new `WalletView`.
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

/// Unsigned L1 send. `utxos` is `{ txid, vout, valueSats, change, index }[]`,
/// `recipients` is `{ address, valueSats }[]`. Returns `{ psbt, preview }`.
#[wasm_bindgen(js_name = buildL1Send)]
pub fn build_l1_send(
    view: &[u8],
    utxos: JsValue,
    recipients: JsValue,
    fee_rate_sat_vb: f64,
    change_index: u32,
) -> Result<JsValue, JsError> {
    let account = keys::Account::from_view_bytes(view).map_err(js_error)?;
    let utxos: Vec<l1::Utxo> = from_js(utxos)?;
    let recipients: Vec<l1::Recipient> = from_js(recipients)?;
    let built = l1::build_send(&account, &utxos, &recipients, fee_rate_sat_vb, change_index)
        .map_err(js_error)?;
    to_js(&built)
}

/// Unsigned BIP300 deposit to sidechain `slot`. `ctip` is `{ txid, vout, raw }` of the slot's current
/// treasury output; the deposit uses its OP_DRIVECHAIN opcode. Returns `{ psbt, preview }`.
#[wasm_bindgen(js_name = buildDeposit)]
#[allow(clippy::too_many_arguments)]
pub fn build_deposit(
    view: &[u8],
    utxos: JsValue,
    slot: u8,
    ctip: JsValue,
    destination: &str,
    amount_sats: u64,
    fee_rate_sat_vb: f64,
    change_index: u32,
) -> Result<JsValue, JsError> {
    let account = keys::Account::from_view_bytes(view).map_err(js_error)?;
    let utxos: Vec<l1::Utxo> = from_js(utxos)?;
    let ctip: deposit::Ctip = from_js(ctip)?;
    let treasury = deposit::Treasury::from_ctip(slot, &ctip).map_err(js_error)?;
    let built = deposit::build(
        &account,
        &utxos,
        treasury,
        destination,
        amount_sats,
        fee_rate_sat_vb,
        change_index,
    )
    .map_err(js_error)?;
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

/// Sign every input of `psbt` with the `WalletSeed` message bytes `seed`.
/// `prev_txs` holds the raw previous transaction of each input. Returns the raw transaction.
#[wasm_bindgen(js_name = signL1)]
pub fn sign_l1(psbt: &[u8], seed: &[u8], prev_txs: JsValue) -> Result<Vec<u8>, JsError> {
    let prev_txs: Vec<serde_bytes::ByteBuf> = from_js(prev_txs)?;
    let prev_txs: Vec<Vec<u8>> = prev_txs.into_iter().map(|tx| tx.into_vec()).collect();
    let seed = keys::seed_from_wallet_seed(seed).map_err(js_error)?;
    l1::sign(psbt, &seed, &prev_txs).map_err(js_error)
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

/// Signed Thunder transfer. `utxos` is `{ outpoint, address, valueSats, addressIndex }[]`,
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

#[cfg(all(test, not(target_arch = "wasm32")))]
mod tests;

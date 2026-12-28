use std::{error::Error as _, str::FromStr as _};

use bitcoin::address::NetworkUnchecked;
use serde::{Deserialize, Serialize};
use thiserror::Error;
use thunder_types::{
    Address, AuthorizedTransaction, GetValue as _, Output, OutputContent, PointedOutput,
    THIS_SIDECHAIN, Transaction, Txid,
    authorization::{self, SigningKey, VerifyingKey},
    bip32, hash,
};
use wasm_bindgen::prelude::*;

const SEED_LEN: usize = 64;

#[derive(Debug, Error)]
pub enum Error {
    #[error("amount overflow")]
    AmountOverflow,
    #[error("failed to authorize the transaction")]
    Authorization(#[from] thunder_types::error::Authorization),
    #[error("failed to derive a key")]
    Bip32(#[from] bip32::Error),
    #[error("deposit address checksum is not correct")]
    DepositAddressChecksum,
    #[error("inputs hold {inputs_sats} sats, but outputs and fee need {needed_sats} sats")]
    InsufficientInputs { inputs_sats: u64, needed_sats: u64 },
    #[error("invalid JSON")]
    Json(#[from] serde_json::Error),
    #[error("no inputs")]
    NoInputs,
    #[error("no recipients")]
    NoRecipients,
    #[error("invalid address")]
    ParseAddress(#[from] thunder_types::error::ParseAddress),
    #[error("invalid mainchain address")]
    ParseMainchainAddress(#[from] bitcoin::address::ParseError),
    #[error("seed must be {SEED_LEN} bytes, got {0}")]
    SeedLength(usize),
    #[error("input {outpoint} is a withdrawal output, which cannot be spent")]
    WithdrawalInput { outpoint: String },
}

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

fn signing_key(seed: &[u8], index: u32) -> Result<SigningKey, Error> {
    if seed.len() != SEED_LEN {
        return Err(Error::SeedLength(seed.len()));
    }
    Ok(bip32::derive_signing_key(seed, index)?)
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DerivedKeys {
    pub address: Address,
    pub verifying_key: VerifyingKey,
}

pub fn derive_keys_inner(seed: &[u8], index: u32) -> Result<DerivedKeys, Error> {
    let verifying_key = VerifyingKey::from(&signing_key(seed, index)?);
    Ok(DerivedKeys {
        address: authorization::get_address(verifying_key),
        verifying_key,
    })
}

/// Derive the address and verifying key at `index` from a 64-byte BIP39
/// seed, as the Thunder node wallet does. Returns JSON.
#[wasm_bindgen(js_name = deriveKeys)]
pub fn derive_keys(seed: &[u8], index: u32) -> Result<String, JsError> {
    let keys = derive_keys_inner(seed, index).map_err(js_error)?;
    serde_json::to_string(&keys).map_err(|err| js_error(err.into()))
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Input {
    /// UTXO as the node RPC `get_utxos` returns it
    pub utxo: PointedOutput,
    /// Key index of the UTXO address
    pub key_index: u32,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Recipient {
    pub address: Address,
    pub value_sats: u64,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TransferRequest {
    pub inputs: Vec<Input>,
    pub recipients: Vec<Recipient>,
    pub fee_sats: u64,
    pub change_address: Address,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WithdrawalRequest {
    pub inputs: Vec<Input>,
    pub mainchain_address: bitcoin::Address<NetworkUnchecked>,
    pub amount_sats: u64,
    pub fee_sats: u64,
    pub mainchain_fee_sats: u64,
    /// Receives the change, and the refund if the withdrawal fails
    pub change_address: Address,
}

#[derive(Debug, Deserialize, Serialize)]
pub struct SignedTransaction {
    pub txid: Txid,
    /// Argument for the node RPC `submit_transaction`
    pub transaction: AuthorizedTransaction,
}

fn sum_sats(values: impl IntoIterator<Item = u64>) -> Result<u64, Error> {
    values.into_iter().try_fold(0u64, |total, value| {
        total.checked_add(value).ok_or(Error::AmountOverflow)
    })
}

/// Add a change output if the inputs hold more than `needed_sats`, and sign
/// each input with the key at its index.
fn sign(
    seed: &[u8],
    inputs: Vec<Input>,
    mut outputs: Vec<Output>,
    needed_sats: u64,
    change_address: Address,
) -> Result<SignedTransaction, Error> {
    if inputs.is_empty() {
        return Err(Error::NoInputs);
    }
    for Input { utxo, key_index: _ } in &inputs {
        match utxo.output.content {
            OutputContent::Value(_) => (),
            OutputContent::Withdrawal { .. } => {
                return Err(Error::WithdrawalInput {
                    outpoint: utxo.outpoint.to_string(),
                });
            }
        }
    }
    let inputs_sats = sum_sats(
        inputs
            .iter()
            .map(|input| input.utxo.output.get_value().to_sat()),
    )?;
    let change_sats = inputs_sats
        .checked_sub(needed_sats)
        .ok_or(Error::InsufficientInputs {
            inputs_sats,
            needed_sats,
        })?;
    if change_sats > 0 {
        outputs.push(Output {
            address: change_address,
            content: OutputContent::Value(bitcoin::Amount::from_sat(change_sats)),
        });
    }
    let signing_keys = inputs
        .iter()
        .map(|input| signing_key(seed, input.key_index))
        .collect::<Result<Vec<_>, _>>()?;
    let addresses_signing_keys: Vec<(Address, &SigningKey)> = inputs
        .iter()
        .zip(&signing_keys)
        .map(|(input, signing_key)| (input.utxo.output.address, signing_key))
        .collect();
    let transaction = Transaction {
        inputs: inputs
            .iter()
            .map(|input| (input.utxo.outpoint, hash(&input.utxo)))
            .collect::<Vec<_>>()
            .into(),
        // The node replaces the proof in `submit_transaction`
        proof: Default::default(),
        outputs: outputs.into(),
    };
    let txid = transaction.txid();
    let transaction = authorization::authorize(rand::rng(), &addresses_signing_keys, transaction)?;
    Ok(SignedTransaction { txid, transaction })
}

pub fn build_and_sign_transfer_inner(
    seed: &[u8],
    request: TransferRequest,
) -> Result<SignedTransaction, Error> {
    let TransferRequest {
        inputs,
        recipients,
        fee_sats,
        change_address,
    } = request;
    if recipients.is_empty() {
        return Err(Error::NoRecipients);
    }
    let needed_sats = sum_sats(
        recipients
            .iter()
            .map(|recipient| recipient.value_sats)
            .chain(std::iter::once(fee_sats)),
    )?;
    let outputs = recipients
        .into_iter()
        .map(|recipient| Output {
            address: recipient.address,
            content: OutputContent::Value(bitcoin::Amount::from_sat(recipient.value_sats)),
        })
        .collect();
    sign(seed, inputs, outputs, needed_sats, change_address)
}

/// Build and sign a Thunder transfer. `request` is a `TransferRequest` as
/// JSON. Returns a `SignedTransaction` as JSON.
#[wasm_bindgen(js_name = buildAndSignTransfer)]
pub fn build_and_sign_transfer(seed: &[u8], request: &str) -> Result<String, JsError> {
    let request = serde_json::from_str(request).map_err(|err| js_error(err.into()))?;
    let signed = build_and_sign_transfer_inner(seed, request).map_err(js_error)?;
    serde_json::to_string(&signed).map_err(|err| js_error(err.into()))
}

pub fn build_and_sign_withdrawal_inner(
    seed: &[u8],
    request: WithdrawalRequest,
) -> Result<SignedTransaction, Error> {
    let WithdrawalRequest {
        inputs,
        mainchain_address,
        amount_sats,
        fee_sats,
        mainchain_fee_sats,
        change_address,
    } = request;
    let needed_sats = sum_sats([amount_sats, mainchain_fee_sats, fee_sats])?;
    let outputs = vec![Output {
        address: change_address,
        content: OutputContent::Withdrawal {
            value: bitcoin::Amount::from_sat(amount_sats),
            main_fee: bitcoin::Amount::from_sat(mainchain_fee_sats),
            main_address: mainchain_address,
        },
    }];
    sign(seed, inputs, outputs, needed_sats, change_address)
}

/// Build and sign a Thunder withdrawal to the mainchain. `request` is a
/// `WithdrawalRequest` as JSON. Returns a `SignedTransaction` as JSON.
#[wasm_bindgen(js_name = buildAndSignWithdrawal)]
pub fn build_and_sign_withdrawal(seed: &[u8], request: &str) -> Result<String, JsError> {
    let request = serde_json::from_str(request).map_err(|err| js_error(err.into()))?;
    let signed = build_and_sign_withdrawal_inner(seed, request).map_err(js_error)?;
    serde_json::to_string(&signed).map_err(|err| js_error(err.into()))
}

/// Format a base58 address as a deposit address, with the sidechain prefix
/// and a checksum.
#[wasm_bindgen(js_name = formatAddress)]
pub fn format_address(address: &str) -> Result<String, JsError> {
    let address = Address::from_str(address).map_err(|err| js_error(err.into()))?;
    Ok(address.format_for_deposit())
}

pub fn parse_address_inner(address: &str) -> Result<Address, Error> {
    let deposit_prefix = format!("s{THIS_SIDECHAIN}_");
    let Some(rest) = address.strip_prefix(&deposit_prefix) else {
        return Ok(Address::from_str(address)?);
    };
    let base58 = rest.split('_').next().unwrap_or_default();
    let parsed = Address::from_str(base58)?;
    if parsed.format_for_deposit() != address {
        return Err(Error::DepositAddressChecksum);
    }
    Ok(parsed)
}

/// Parse a base58 address or a deposit address. Returns the base58 address.
#[wasm_bindgen(js_name = parseAddress)]
pub fn parse_address(address: &str) -> Result<String, JsError> {
    let address = parse_address_inner(address).map_err(js_error)?;
    Ok(address.as_base58())
}

#[cfg(test)]
mod tests;

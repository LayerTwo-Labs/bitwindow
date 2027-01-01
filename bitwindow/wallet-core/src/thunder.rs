use std::str::FromStr as _;

use bitcoin::hashes::Hash as _;
use serde::Deserialize;
use thunder_types::{
    Address, AuthorizedTransaction, GetValue as _, M6id, Output, OutputContent, PointedOutput,
    THIS_SIDECHAIN, Transaction,
    authorization::{self, SigningKey, VerifyingKey},
    bip32, hash,
    transaction::OutPoint,
};

use crate::{Error, connect, keys::Seed, network::Network};

/// Key index of position 0 in `WalletView.thunder_addresses`. The node wallet starts at 1.
const FIRST_KEY_INDEX: u32 = 1;

fn signing_key(root: &[u8], position: u32) -> Result<SigningKey, Error> {
    let index = position
        .checked_add(FIRST_KEY_INDEX)
        .ok_or(Error::ThunderAddressIndex(position))?;
    Ok(bip32::derive_signing_key(root, index)?)
}

/// Thunder address at `position` of the keys of `root`.
pub fn root_address(root: &[u8], position: u32) -> Result<Address, Error> {
    let verifying_key = VerifyingKey::from(&signing_key(root, position)?);
    Ok(authorization::get_address(verifying_key))
}

/// Thunder address at `position` of `WalletView.thunder_addresses`.
pub fn address(seed: &Seed, position: u32) -> Result<Address, Error> {
    root_address(seed.as_slice(), position)
}

pub fn parse_address_bytes(bytes: &[u8]) -> Result<Address, Error> {
    let bytes: [u8; 20] = bytes
        .try_into()
        .map_err(|_| Error::ThunderAddressLength(bytes.len()))?;
    Ok(Address(bytes))
}

pub(crate) fn hash32(field: &'static str, bytes: &[u8]) -> Result<[u8; 32], Error> {
    bytes.try_into().map_err(|_| Error::HashLength {
        field,
        len: bytes.len(),
    })
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OutPointRef {
    #[serde(with = "serde_bytes")]
    pub txid: Vec<u8>,
    pub vout: u32,
}

/// `web.v1.ThunderOutPoint`. Txids and the M6ID are in internal byte order.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ThunderOutPoint {
    Regular(OutPointRef),
    Coinbase(OutPointRef),
    Deposit(OutPointRef),
    #[serde(rename_all = "camelCase")]
    UnsuccessfulWithdrawal {
        #[serde(with = "serde_bytes")]
        m6id: Vec<u8>,
        height: u32,
        vout: u32,
    },
}

impl ThunderOutPoint {
    fn to_outpoint(&self) -> Result<OutPoint, Error> {
        Ok(match self {
            Self::Regular(r) => OutPoint::Regular {
                txid: hash32("txid", &r.txid)?.into(),
                vout: r.vout,
            },
            Self::Coinbase(r) => OutPoint::Coinbase {
                txid: hash32("txid", &r.txid)?.into(),
                vout: r.vout,
            },
            Self::Deposit(r) => OutPoint::Deposit(bitcoin::OutPoint {
                txid: bitcoin::Txid::from_byte_array(hash32("txid", &r.txid)?),
                vout: r.vout,
            }),
            Self::UnsuccessfulWithdrawal { m6id, height, vout } => {
                OutPoint::UnsuccessfulWithdrawal {
                    m6id: M6id(bitcoin::Txid::from_byte_array(hash32("m6id", m6id)?)),
                    height: *height,
                    vout: *vout,
                }
            }
        })
    }
}

/// Withdrawal content that an output keeps, such as one an unsuccessful bundle gives back
#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UtxoWithdrawal {
    pub mainchain_address: String,
    pub mainchain_fee_sats: u64,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Utxo {
    pub outpoint: ThunderOutPoint,
    #[serde(with = "serde_bytes")]
    pub address: Vec<u8>,
    /// With `withdrawal`, the payout and the mainchain fee, as `web.v1.Utxo.value_sats`
    pub value_sats: u64,
    /// Position of `address` in `WalletView.thunder_addresses`, or in the site addresses of `site_origin`
    pub address_index: u32,
    #[serde(default)]
    pub site_origin: Option<String>,
    /// Sidechain slot of the site key
    #[serde(default)]
    pub site_slot: Option<u32>,
    #[serde(default)]
    pub withdrawal: Option<UtxoWithdrawal>,
}

impl Utxo {
    fn content(&self) -> Result<OutputContent, Error> {
        Ok(match &self.withdrawal {
            None => OutputContent::Value(bitcoin::Amount::from_sat(self.value_sats)),
            Some(withdrawal) => OutputContent::Withdrawal {
                value: bitcoin::Amount::from_sat(
                    self.value_sats
                        .checked_sub(withdrawal.mainchain_fee_sats)
                        .ok_or(Error::WithdrawalFee {
                            value_sats: self.value_sats,
                            mainchain_fee_sats: withdrawal.mainchain_fee_sats,
                        })?,
                ),
                main_fee: bitcoin::Amount::from_sat(withdrawal.mainchain_fee_sats),
                main_address: bitcoin::Address::from_str(&withdrawal.mainchain_address)?,
            },
        })
    }
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Recipient {
    #[serde(with = "serde_bytes")]
    pub address: Vec<u8>,
    pub value_sats: u64,
}

fn sum_sats(values: impl IntoIterator<Item = u64>) -> Result<u64, Error> {
    values.into_iter().try_fold(0u64, |total, value| {
        total.checked_add(value).ok_or(Error::AmountOverflow)
    })
}

/// Add a change output if the inputs hold more than `needed_sats`, and sign each input.
fn sign(
    seed: &Seed,
    utxos: &[Utxo],
    mut outputs: Vec<Output>,
    needed_sats: u64,
    change_address: Address,
) -> Result<AuthorizedTransaction, Error> {
    if utxos.is_empty() {
        return Err(Error::NoInputs);
    }
    let mut pointed = Vec::with_capacity(utxos.len());
    let mut signing_keys = Vec::with_capacity(utxos.len());
    for (input, utxo) in utxos.iter().enumerate() {
        let address = parse_address_bytes(&utxo.address)?;
        let key = match &utxo.site_origin {
            None => signing_key(seed.as_slice(), utxo.address_index)?,
            Some(origin) => {
                let root = connect::site_coin_root(seed, origin, utxo.site_slot, input)?;
                signing_key(root.as_slice(), utxo.address_index)?
            }
        };
        if authorization::get_address(VerifyingKey::from(&key)) != address {
            return Err(Error::ThunderAddressMismatch { input });
        }
        pointed.push(PointedOutput {
            outpoint: utxo.outpoint.to_outpoint()?,
            output: Output {
                address,
                content: utxo.content()?,
            },
        });
        signing_keys.push(key);
    }
    let available_sats = sum_sats(pointed.iter().map(|utxo| utxo.output.get_value().to_sat()))?;
    let change_sats = available_sats
        .checked_sub(needed_sats)
        .ok_or(Error::InsufficientFunds {
            available_sats,
            needed_sats,
        })?;
    if change_sats > 0 {
        outputs.push(Output {
            address: change_address,
            content: OutputContent::Value(bitcoin::Amount::from_sat(change_sats)),
        });
    }
    let addresses_signing_keys: Vec<(Address, &SigningKey)> = pointed
        .iter()
        .zip(&signing_keys)
        .map(|(utxo, key)| (utxo.output.address, key))
        .collect();
    let transaction = Transaction {
        inputs: pointed
            .iter()
            .map(|utxo| (utxo.outpoint, hash(utxo)))
            .collect::<Vec<_>>()
            .into(),
        // The node replaces the proof in `submit_transaction`.
        proof: Default::default(),
        outputs: outputs.into(),
    };
    Ok(authorization::authorize(
        rand::rng(),
        &addresses_signing_keys,
        transaction,
    )?)
}

pub fn transfer(
    seed: &Seed,
    utxos: &[Utxo],
    recipients: &[Recipient],
    fee_sats: u64,
    change_address: &[u8],
) -> Result<AuthorizedTransaction, Error> {
    if recipients.is_empty() {
        return Err(Error::NoRecipients);
    }
    let needed_sats = sum_sats(
        recipients
            .iter()
            .map(|recipient| recipient.value_sats)
            .chain([fee_sats]),
    )?;
    let outputs = recipients
        .iter()
        .map(|recipient| {
            Ok(Output {
                address: parse_address_bytes(&recipient.address)?,
                content: OutputContent::Value(bitcoin::Amount::from_sat(recipient.value_sats)),
            })
        })
        .collect::<Result<Vec<_>, Error>>()?;
    sign(
        seed,
        utxos,
        outputs,
        needed_sats,
        parse_address_bytes(change_address)?,
    )
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Withdrawal {
    /// L1 address on `network`
    pub mainchain_address: String,
    pub amount_sats: u64,
    pub fee_sats: u64,
    pub mainchain_fee_sats: u64,
    /// Receives the change, and the refund if the withdrawal fails
    #[serde(with = "serde_bytes")]
    pub change_address: Vec<u8>,
}

pub fn withdrawal(
    seed: &Seed,
    network: Network,
    utxos: &[Utxo],
    withdrawal: &Withdrawal,
) -> Result<AuthorizedTransaction, Error> {
    let main_address = bitcoin::Address::from_str(&withdrawal.mainchain_address)?;
    main_address
        .clone()
        .require_network(network.bitcoin())
        .map_err(Error::AddressNetwork)?;
    let change_address = parse_address_bytes(&withdrawal.change_address)?;
    let needed_sats = sum_sats([
        withdrawal.amount_sats,
        withdrawal.mainchain_fee_sats,
        withdrawal.fee_sats,
    ])?;
    let outputs = vec![Output {
        address: change_address,
        content: OutputContent::Withdrawal {
            value: bitcoin::Amount::from_sat(withdrawal.amount_sats),
            main_fee: bitcoin::Amount::from_sat(withdrawal.mainchain_fee_sats),
            main_address,
        },
    }];
    sign(seed, utxos, outputs, needed_sats, change_address)
}

/// Deposit form `s<slot>_<base58>_<checksum>` of a Thunder address.
pub fn deposit_address(address: &[u8]) -> Result<String, Error> {
    Ok(parse_address_bytes(address)?.format_for_deposit())
}

/// Address bytes of a base58 or deposit-form Thunder address.
pub fn parse_address(address: &str) -> Result<Address, Error> {
    let deposit_prefix = format!("s{THIS_SIDECHAIN}_");
    let Some(rest) = address.strip_prefix(&deposit_prefix) else {
        return Ok(Address::from_str(address)?);
    };
    let base58 = rest.split('_').next().unwrap_or_default();
    let parsed = Address::from_str(base58)?;
    if parsed.format_for_deposit() != address {
        return Err(Error::ThunderDepositAddress);
    }
    Ok(parsed)
}

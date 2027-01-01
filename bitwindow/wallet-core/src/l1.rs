use std::{collections::HashMap, str::FromStr as _};

use bdk_coin_select::{
    Candidate, ChangePolicy, CoinSelector, DrainWeights, FeeRate, TXIN_BASE_WEIGHT, Target,
    TargetFee, TargetOutputs, metrics::LowestFee,
};
use bitcoin::hashes::Hash as _;
use bitcoin::{
    Amount, EcdsaSighashType, OutPoint, Psbt, ScriptBuf, Sequence, Transaction, TxIn, TxOut, Txid,
    Witness,
    bip32::{ChildNumber, DerivationPath},
    consensus::{deserialize, serialize},
    ecdsa,
    psbt::raw::ProprietaryKey,
    script::PushBytesBuf,
    secp256k1::{Message, Secp256k1},
    sighash::SighashCache,
    transaction::Version,
};
use miniscript::{DefiniteDescriptorKey, Descriptor, psbt::PsbtExt as _};
use serde::{Deserialize, Serialize};

use crate::{
    Error, connect,
    keys::{Account, Master, Seed, account_path},
    network::Network,
};

/// Coin selection rounds before the largest-first fallback.
const BNB_ROUNDS: usize = 100_000;
const P2WPKH_DUST_SATS: u64 = 294;
/// The witness item count, which `max_weight_to_satisfy` leaves out.
const WITNESS_COUNT_WEIGHT: u64 = 1;
/// Largest OP_RETURN data that Bitcoin Core 30 relays by default (`-datacarriersize`).
const MAX_OP_RETURN_LEN: usize = 100_000;
const SITE_KEY_PREFIX: &[u8] = b"BitWindow";
const SITE_ORIGIN_SUBTYPE: u8 = 0;

/// The PSBT input field that holds the origin of a site coin.
pub fn site_origin_key() -> ProprietaryKey {
    ProprietaryKey {
        prefix: SITE_KEY_PREFIX.to_vec(),
        subtype: SITE_ORIGIN_SUBTYPE,
        key: Vec::new(),
    }
}

/// The miner fee of an L1 send.
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Fee {
    RateSatVb(f64),
    /// The exact fee. Change below dust adds to it.
    Sats(u64),
}

/// The site that a coin pays.
#[derive(Debug, Deserialize)]
pub struct Site {
    pub origin: String,
    /// `[fingerprint/path]xpub` of the site account
    pub account: String,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Utxo {
    /// Internal byte order
    #[serde(with = "serde_bytes")]
    pub txid: Vec<u8>,
    pub vout: u32,
    pub value_sats: u64,
    pub change: bool,
    pub index: u32,
    /// Set for a coin at payment address `index` of a site
    #[serde(default)]
    pub site: Option<Site>,
}

impl Utxo {
    fn descriptor(&self, account: &Account) -> Result<Descriptor<DefiniteDescriptorKey>, Error> {
        let Some(site) = &self.site else {
            return account.descriptor(self.change, self.index);
        };
        if self.change {
            return Err(Error::SiteChange { index: self.index });
        }
        connect::site_account(account, &site.origin, &site.account)?.descriptor(false, self.index)
    }
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Recipient {
    pub address: String,
    pub value_sats: u64,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AddressInfo {
    pub index: u32,
    pub address: String,
    #[serde(with = "serde_bytes")]
    pub script_pubkey: Vec<u8>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PreviewInput {
    #[serde(with = "serde_bytes")]
    pub txid: Vec<u8>,
    pub vout: u32,
    pub value_sats: u64,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PreviewOutput {
    /// Unset for a script with no address, such as OP_RETURN
    pub address: Option<String>,
    #[serde(with = "serde_bytes")]
    pub script_pubkey: Vec<u8>,
    pub value_sats: u64,
    pub change: bool,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Preview {
    pub inputs: Vec<PreviewInput>,
    pub outputs: Vec<PreviewOutput>,
    pub fee_sats: u64,
    pub vsize: u64,
}

#[derive(Debug, Serialize)]
pub struct Built {
    #[serde(with = "serde_bytes")]
    pub psbt: Vec<u8>,
    pub preview: Preview,
}

pub fn addresses(
    account: &Account,
    change: bool,
    start: u32,
    count: u32,
) -> Result<Vec<AddressInfo>, Error> {
    let end = start.checked_add(count).ok_or(Error::AddressRange)?;
    (start..end)
        .map(|index| {
            let address = account.address(change, index)?;
            Ok(AddressInfo {
                index,
                script_pubkey: address.script_pubkey().into_bytes(),
                address: address.to_string(),
            })
        })
        .collect()
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OutputScript {
    /// Unset for a script with no address, such as OP_RETURN
    pub address: Option<String>,
    /// The btcd/Core name, such as `witness_v0_keyhash` or `nulldata`
    pub script_type: &'static str,
}

pub fn output_script(network: Network, script_pubkey: &[u8]) -> OutputScript {
    let script = bitcoin::Script::from_bytes(script_pubkey);
    let script_type = if script.is_p2pkh() {
        "pubkeyhash"
    } else if script.is_p2sh() {
        "scripthash"
    } else if script.is_p2wpkh() {
        "witness_v0_keyhash"
    } else if script.is_p2wsh() {
        "witness_v0_scripthash"
    } else if script.is_p2tr() {
        "witness_v1_taproot"
    } else if script.is_witness_program() {
        "witness_unknown"
    } else if script.is_op_return() {
        "nulldata"
    } else if script.is_p2pk() {
        "pubkey"
    } else if script.is_multisig() {
        "multisig"
    } else {
        "nonstandard"
    };
    OutputScript {
        address: bitcoin::Address::from_script(script, network.bitcoin())
            .ok()
            .map(|address| address.to_string()),
        script_type,
    }
}

pub fn parse_address(network: Network, address: &str) -> Result<bitcoin::Address, Error> {
    bitcoin::Address::from_str(address)?
        .require_network(network.bitcoin())
        .map_err(Error::AddressNetwork)
}

fn txid(bytes: &[u8]) -> Result<Txid, Error> {
    let bytes: [u8; 32] = bytes.try_into().map_err(|_| Error::HashLength {
        field: "txid",
        len: bytes.len(),
    })?;
    Ok(Txid::from_byte_array(bytes))
}

fn fee_rate(sat_per_vb: f64) -> Result<FeeRate, Error> {
    if !sat_per_vb.is_finite() || sat_per_vb < 1.0 {
        return Err(Error::FeeRate { sat_per_vb });
    }
    Ok(FeeRate::from_sat_per_vb(sat_per_vb as f32))
}

fn sum_sats(values: impl IntoIterator<Item = u64>) -> Result<u64, Error> {
    values.into_iter().try_fold(0u64, |total, value| {
        total.checked_add(value).ok_or(Error::AmountOverflow)
    })
}

/// Select coins for `outputs`, add change last, and make a PSBT.
pub fn build(
    account: &Account,
    utxos: &[Utxo],
    outputs: Vec<TxOut>,
    fee: Fee,
    change_index: u32,
) -> Result<Built, Error> {
    if utxos.is_empty() {
        return Err(Error::NoInputs);
    }
    if outputs.is_empty() {
        return Err(Error::NoRecipients);
    }
    // A fixed fee funds like an output with no weight, at a zero fee rate.
    let (rate, fixed_fee_sats) = match fee {
        Fee::RateSatVb(sat_per_vb) => (fee_rate(sat_per_vb)?, None),
        Fee::Sats(sats) => (FeeRate::ZERO, Some(sats)),
    };
    let input_descriptors = utxos
        .iter()
        .map(|utxo| utxo.descriptor(account))
        .collect::<Result<Vec<_>, _>>()?;
    let candidates = utxos
        .iter()
        .zip(&input_descriptors)
        .map(|(utxo, descriptor)| {
            Ok(Candidate::new(
                utxo.value_sats,
                descriptor.max_weight_to_satisfy()?.to_wu() + WITNESS_COUNT_WEIGHT,
                true,
            ))
        })
        .collect::<Result<Vec<_>, Error>>()?;
    let change_descriptor = account.descriptor(true, change_index)?;
    let change_script = change_descriptor.script_pubkey();
    let drain_weights = DrainWeights {
        output_weight: TxOut {
            value: Amount::ZERO,
            script_pubkey: change_script.clone(),
        }
        .weight()
        .to_wu(),
        spend_weight: TXIN_BASE_WEIGHT
            + change_descriptor.max_weight_to_satisfy()?.to_wu()
            + WITNESS_COUNT_WEIGHT,
        n_outputs: 1,
    };
    let target = Target {
        fee: TargetFee::from_feerate(rate),
        outputs: TargetOutputs::fund_outputs(
            outputs
                .iter()
                .map(|out| (out.weight().to_wu(), out.value.to_sat()))
                .chain(fixed_fee_sats.map(|sats| (0, sats))),
        ),
    };
    let change_policy =
        ChangePolicy::min_value_and_waste(drain_weights, P2WPKH_DUST_SATS, rate, rate);
    let mut selector = CoinSelector::new(&candidates);
    // At a fixed fee every selection pays the same, and the LowestFee bound
    // fails its f32 `ideal_fee >= 0` assert at a zero rate.
    let bnb_selected = fixed_fee_sats.is_none()
        && selector
            .run_bnb(
                LowestFee {
                    target,
                    long_term_feerate: rate,
                    change_policy,
                },
                BNB_ROUNDS,
            )
            .is_ok();
    if !bnb_selected {
        selector.sort_candidates_by_descending_value_pwu();
        selector
            .select_until_target_met(target)
            .map_err(|_| Error::InsufficientFunds {
                available_sats: candidates.iter().map(|c| c.value).sum(),
                needed_sats: target.value(),
            })?;
    }
    let drain = selector.drain(target, change_policy);

    let selected: Vec<usize> = selector.selected_indices().iter().copied().collect();
    let mut tx_outputs = outputs;
    let mut change_vout = None;
    if drain.is_some() {
        change_vout = Some(tx_outputs.len());
        tx_outputs.push(TxOut {
            value: Amount::from_sat(drain.value),
            script_pubkey: change_script,
        });
    }
    let tx = Transaction {
        version: Version::TWO,
        lock_time: account.network.lock_time(),
        input: selected
            .iter()
            .map(|&i| {
                Ok(TxIn {
                    previous_output: OutPoint {
                        txid: txid(&utxos[i].txid)?,
                        vout: utxos[i].vout,
                    },
                    script_sig: ScriptBuf::new(),
                    sequence: Sequence::ENABLE_RBF_NO_LOCKTIME,
                    witness: Witness::new(),
                })
            })
            .collect::<Result<Vec<_>, Error>>()?,
        output: tx_outputs,
    };
    let mut psbt = Psbt::from_unsigned_tx(tx)?;
    for (psbt_index, &i) in selected.iter().enumerate() {
        psbt.inputs[psbt_index].witness_utxo = Some(TxOut {
            value: Amount::from_sat(utxos[i].value_sats),
            script_pubkey: input_descriptors[i].script_pubkey(),
        });
        psbt.update_input_with_descriptor(psbt_index, &input_descriptors[i])
            .map_err(|_| Error::PsbtUpdate)?;
        if let Some(site) = &utxos[i].site {
            psbt.inputs[psbt_index]
                .proprietary
                .insert(site_origin_key(), site.origin.clone().into_bytes());
        }
    }
    if let Some(vout) = change_vout {
        psbt.update_output_with_descriptor(vout, &change_descriptor)
            .map_err(|_| Error::PsbtUpdate)?;
    }

    let inputs_sats = sum_sats(selected.iter().map(|&i| utxos[i].value_sats))?;
    let outputs_sats = sum_sats(psbt.unsigned_tx.output.iter().map(|out| out.value.to_sat()))?;
    let fee_sats = inputs_sats
        .checked_sub(outputs_sats)
        .ok_or(Error::AmountOverflow)?;
    let weight = selector.weight(target.outputs, drain.weights);
    let vsize = weight.div_ceil(4);
    if fixed_fee_sats.is_some() && fee_sats < vsize {
        return Err(Error::FeeBelowRelay { fee_sats, vsize });
    }
    let preview = Preview {
        inputs: selected
            .iter()
            .map(|&i| PreviewInput {
                txid: utxos[i].txid.clone(),
                vout: utxos[i].vout,
                value_sats: utxos[i].value_sats,
            })
            .collect(),
        outputs: psbt
            .unsigned_tx
            .output
            .iter()
            .enumerate()
            .map(|(vout, out)| PreviewOutput {
                address: bitcoin::Address::from_script(
                    &out.script_pubkey,
                    account.network.bitcoin(),
                )
                .ok()
                .map(|address| address.to_string()),
                script_pubkey: out.script_pubkey.to_bytes(),
                value_sats: out.value.to_sat(),
                change: Some(vout) == change_vout,
            })
            .collect(),
        fee_sats,
        vsize,
    };
    Ok(Built {
        psbt: psbt.serialize(),
        preview,
    })
}

/// Pay `recipients`, then add an OP_RETURN with `op_return` data if it is set.
pub fn build_send(
    account: &Account,
    utxos: &[Utxo],
    recipients: &[Recipient],
    fee_rate_sat_vb: f64,
    change_index: u32,
    op_return: Option<&[u8]>,
) -> Result<Built, Error> {
    if recipients.is_empty() {
        return Err(Error::NoRecipients);
    }
    let mut outputs = recipients
        .iter()
        .map(|recipient| {
            let script_pubkey = parse_address(account.network, &recipient.address)?.script_pubkey();
            let dust_sats = script_pubkey.minimal_non_dust().to_sat();
            if recipient.value_sats < dust_sats {
                return Err(Error::Dust {
                    value_sats: recipient.value_sats,
                    dust_sats,
                });
            }
            Ok(TxOut {
                value: Amount::from_sat(recipient.value_sats),
                script_pubkey,
            })
        })
        .collect::<Result<Vec<_>, Error>>()?;
    if let Some(data) = op_return {
        outputs.push(op_return_output(data)?);
    }
    build(
        account,
        utxos,
        outputs,
        Fee::RateSatVb(fee_rate_sat_vb),
        change_index,
    )
}

/// Put `data` in an OP_RETURN, with change as the only other output.
pub fn build_data(
    account: &Account,
    utxos: &[Utxo],
    data: &[u8],
    fee: Fee,
    change_index: u32,
) -> Result<Built, Error> {
    build(
        account,
        utxos,
        vec![op_return_output(data)?],
        fee,
        change_index,
    )
}

fn op_return_output(data: &[u8]) -> Result<TxOut, Error> {
    if data.len() > MAX_OP_RETURN_LEN {
        return Err(Error::OpReturnLength {
            len: data.len(),
            max: MAX_OP_RETURN_LEN,
        });
    }
    Ok(TxOut {
        value: Amount::ZERO,
        script_pubkey: ScriptBuf::new_op_return(PushBytesBuf::try_from(data.to_vec())?),
    })
}

/// Check that `path` is m/84'/coin'/0'/change/index.
fn check_input_path(path: &DerivationPath, input: usize) -> Result<(), Error> {
    let ok = path.len() == 5
        && [Network::Signet, Network::ECash]
            .iter()
            .any(|&network| path[..3] == account_path(network)[..])
        && matches!(path[3], ChildNumber::Normal { index: 0 | 1 })
        && path[4].is_normal();
    if ok {
        Ok(())
    } else {
        Err(Error::InputKeyPath { input })
    }
}

/// Check that `path` is a payment address path of the site at `origin`.
fn check_site_path(path: &DerivationPath, origin: &[u8], input: usize) -> Result<(), Error> {
    let origin = std::str::from_utf8(origin).map_err(|_| Error::InputSitePath { input })?;
    let ok = match path[..] {
        [.., ChildNumber::Normal { index }] => {
            *path == connect::site_l1_address_path(origin, index)?
        }
        _ => false,
    };
    if ok {
        Ok(())
    } else {
        Err(Error::InputSitePath { input })
    }
}

/// Sign every input of `psbt` with keys from `seed`. Each input must match an
/// output of its raw previous transaction in `prev_txs`.
pub fn sign(psbt: &[u8], seed: &Seed, prev_txs: &[Vec<u8>]) -> Result<Vec<u8>, Error> {
    let psbt = Psbt::deserialize(psbt)?;
    if psbt.inputs.is_empty() {
        return Err(Error::NoInputs);
    }
    let prev_txs = prev_txs
        .iter()
        .map(|raw| {
            let tx: Transaction = deserialize(raw)?;
            Ok((tx.compute_txid(), tx))
        })
        .collect::<Result<HashMap<_, _>, Error>>()?;
    let secp = Secp256k1::new();
    let master = Master::new(seed)?;
    let fingerprint = master.fingerprint(&secp);

    for (input, txin) in psbt.unsigned_tx.input.iter().enumerate() {
        let prev_tx = prev_txs
            .get(&txin.previous_output.txid)
            .ok_or(Error::MissingPrevTx { input })?;
        let prevout = prev_tx
            .output
            .get(txin.previous_output.vout as usize)
            .ok_or(Error::PrevoutMismatch { input })?;
        let psbt_input = &psbt.inputs[input];
        let witness_utxo = psbt_input
            .witness_utxo
            .as_ref()
            .ok_or(Error::MissingWitnessUtxo { input })?;
        if witness_utxo != prevout {
            return Err(Error::PrevoutMismatch { input });
        }
        if let Some(non_witness_utxo) = &psbt_input.non_witness_utxo
            && non_witness_utxo != prev_tx
        {
            return Err(Error::PrevoutMismatch { input });
        }
    }

    let mut cache = SighashCache::new(&psbt.unsigned_tx);
    let mut witnesses = Vec::with_capacity(psbt.inputs.len());
    for (input, psbt_input) in psbt.inputs.iter().enumerate() {
        let [(pubkey, (key_fingerprint, path))] =
            psbt_input.bip32_derivation.iter().collect::<Vec<_>>()[..]
        else {
            return Err(Error::InputKeyMismatch { input });
        };
        if *key_fingerprint != fingerprint {
            return Err(Error::InputKeyMismatch { input });
        }
        match psbt_input.proprietary.get(&site_origin_key()) {
            None => check_input_path(path, input)?,
            Some(origin) => check_site_path(path, origin, input)?,
        }
        let key = master.derive(&secp, path)?;
        let public_key = bitcoin::PublicKey::new(key.0.private_key.public_key(&secp));
        if public_key.inner != *pubkey {
            return Err(Error::InputKeyMismatch { input });
        }
        let witness_utxo = psbt_input
            .witness_utxo
            .as_ref()
            .ok_or(Error::MissingWitnessUtxo { input })?;
        let compressed = bitcoin::CompressedPublicKey(public_key.inner);
        if witness_utxo.script_pubkey != ScriptBuf::new_p2wpkh(&compressed.wpubkey_hash()) {
            return Err(Error::InputKeyMismatch { input });
        }
        let sighash = cache.p2wpkh_signature_hash(
            input,
            &witness_utxo.script_pubkey,
            witness_utxo.value,
            EcdsaSighashType::All,
        )?;
        let signature = ecdsa::Signature::sighash_all(
            secp.sign_ecdsa(&Message::from(sighash), &key.0.private_key),
        );
        witnesses.push(Witness::p2wpkh(&signature, &public_key.inner));
    }
    let mut tx = psbt.unsigned_tx.clone();
    for (txin, witness) in tx.input.iter_mut().zip(witnesses) {
        txin.witness = witness;
    }
    Ok(serialize(&tx))
}

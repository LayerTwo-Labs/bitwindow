use std::str::FromStr as _;

use bitcoin::hashes::Hash as _;
use coinshift_types::{
    Address, AuthorizedTransaction, GetValue as _, M6id, Output, OutputContent, ParentChainType,
    PointedOutput, SwapId, THIS_SIDECHAIN, Transaction, TxData,
    authorization::{self, SigningKey, VerifyingKey},
    bip32, hash,
    l1_proof::{self, L1PaymentProof},
    transaction::OutPoint,
};
use serde::Deserialize;

use crate::{
    Error,
    keys::Seed,
    network::Network,
    thunder::{ThunderOutPoint, UtxoWithdrawal, hash32},
};

/// Key index of position 0 in `WalletView.coinshift_addresses`. The node wallet starts at 1.
const FIRST_KEY_INDEX: u32 = 1;

fn signing_key(seed: &Seed, position: u32) -> Result<SigningKey, Error> {
    let index = position
        .checked_add(FIRST_KEY_INDEX)
        .ok_or(Error::CoinshiftAddressIndex(position))?;
    Ok(bip32::derive_signing_key(seed.as_slice(), index)?)
}

fn key_address(key: &SigningKey) -> Address {
    authorization::get_address(VerifyingKey::from(key))
}

/// Coinshift address at `position` of `WalletView.coinshift_addresses`.
pub fn address(seed: &Seed, position: u32) -> Result<Address, Error> {
    Ok(key_address(&signing_key(seed, position)?))
}

pub fn parse_address_bytes(bytes: &[u8]) -> Result<Address, Error> {
    let bytes: [u8; 20] = bytes
        .try_into()
        .map_err(|_| Error::CoinshiftAddressLength(bytes.len()))?;
    Ok(Address(bytes))
}

pub fn parse_swap_id(bytes: &[u8]) -> Result<SwapId, Error> {
    Ok(SwapId(hash32("swapId", bytes)?))
}

/// Deposit form `s15_<base58>_<checksum>` of a Coinshift address.
pub fn deposit_address(address: &[u8]) -> Result<String, Error> {
    Ok(parse_address_bytes(address)?.format_for_deposit())
}

/// Address of a base58 or deposit-form Coinshift address.
pub fn parse_address(address: &str) -> Result<Address, Error> {
    if address.starts_with(&format!("s{THIS_SIDECHAIN}_")) {
        Ok(Address::from_deposit_address(address)?)
    } else {
        Ok(Address::from_str(address)?)
    }
}

/// Data of the OP_RETURN output that an L1 payment needs to claim `swap_id` for `claimer`.
pub fn payment_commitment(swap_id: &[u8], claimer: &[u8]) -> Result<Vec<u8>, Error> {
    Ok(l1_proof::payment_commitment(
        &parse_swap_id(swap_id)?,
        &parse_address_bytes(claimer)?,
    ))
}

fn parent_chain(network: Network) -> Result<ParentChainType, Error> {
    match network {
        Network::Signet => Ok(ParentChainType::Signet),
        Network::Regtest => Ok(ParentChainType::Regtest),
        Network::ECash => Err(Error::CoinshiftNetwork(network.id())),
    }
}

fn to_outpoint(outpoint: &ThunderOutPoint) -> Result<OutPoint, Error> {
    Ok(match outpoint {
        ThunderOutPoint::Regular(r) => OutPoint::Regular {
            txid: hash32("txid", &r.txid)?.into(),
            vout: r.vout,
        },
        ThunderOutPoint::Coinbase(r) => OutPoint::Coinbase {
            txid: hash32("txid", &r.txid)?.into(),
            vout: r.vout,
        },
        ThunderOutPoint::Deposit(r) => OutPoint::Deposit(bitcoin::OutPoint {
            txid: bitcoin::Txid::from_byte_array(hash32("txid", &r.txid)?),
            vout: r.vout,
        }),
        ThunderOutPoint::UnsuccessfulWithdrawal { m6id, height, vout } => {
            OutPoint::UnsuccessfulWithdrawal {
                m6id: M6id(bitcoin::Txid::from_byte_array(hash32("m6id", m6id)?)),
                height: *height,
                vout: *vout,
            }
        }
    })
}

/// A Coinshift output of the wallet.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Utxo {
    pub outpoint: ThunderOutPoint,
    #[serde(with = "serde_bytes")]
    pub address: Vec<u8>,
    /// With `withdrawal`, the payout and the mainchain fee, as `web.v1.Utxo.value_sats`
    pub value_sats: u64,
    /// Position of `address` in `WalletView.coinshift_addresses`
    pub address_index: u32,
    #[serde(default)]
    pub withdrawal: Option<UtxoWithdrawal>,
    /// Set for a `SwapPending` output, which only a claim or a cancel of its swap can spend
    #[serde(default, with = "serde_bytes")]
    pub swap_id: Option<Vec<u8>>,
}

impl Utxo {
    fn content(&self) -> Result<OutputContent, Error> {
        let value = bitcoin::Amount::from_sat(self.value_sats);
        Ok(match &self.withdrawal {
            None => OutputContent::Value(value),
            Some(withdrawal) => OutputContent::Withdrawal {
                value: value
                    .checked_sub(bitcoin::Amount::from_sat(withdrawal.mainchain_fee_sats))
                    .ok_or(Error::WithdrawalFee {
                        value_sats: self.value_sats,
                        mainchain_fee_sats: withdrawal.mainchain_fee_sats,
                    })?,
                main_fee: bitcoin::Amount::from_sat(withdrawal.mainchain_fee_sats),
                main_address: bitcoin::Address::from_str(&withdrawal.mainchain_address)?,
            },
        })
    }
}

/// A `SwapPending` output of a swap. Any wallet can read it from the chain.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EscrowUtxo {
    pub outpoint: ThunderOutPoint,
    /// The swap creator
    #[serde(with = "serde_bytes")]
    pub address: Vec<u8>,
    pub value_sats: u64,
    #[serde(with = "serde_bytes")]
    pub swap_id: Vec<u8>,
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

/// An input and the key that signs it. `signer` is the address that the key must hash to.
struct Input {
    pointed: PointedOutput,
    key: SigningKey,
    signer: Address,
}

/// Inputs of the wallet's own coins. Refuses a coin that a swap locks.
fn own_inputs(seed: &Seed, utxos: &[Utxo]) -> Result<Vec<Input>, Error> {
    if utxos.is_empty() {
        return Err(Error::NoInputs);
    }
    utxos
        .iter()
        .enumerate()
        .map(|(input, utxo)| {
            if utxo.swap_id.is_some() {
                return Err(Error::CoinshiftEscrowInput { input });
            }
            let address = parse_address_bytes(&utxo.address)?;
            let key = signing_key(seed, utxo.address_index)?;
            if key_address(&key) != address {
                return Err(Error::CoinshiftAddressMismatch { input });
            }
            Ok(Input {
                pointed: PointedOutput {
                    outpoint: to_outpoint(&utxo.outpoint)?,
                    output: Output {
                        address,
                        content: utxo.content()?,
                    },
                },
                key,
                signer: address,
            })
        })
        .collect()
}

/// Inputs of the `SwapPending` outputs of `swap_id`, each signed by `key`.
fn escrow_inputs(
    escrow: &[EscrowUtxo],
    swap_id: SwapId,
    key: &SigningKey,
) -> Result<Vec<Input>, Error> {
    if escrow.is_empty() {
        return Err(Error::NoInputs);
    }
    let signer = key_address(key);
    escrow
        .iter()
        .enumerate()
        .map(|(input, utxo)| {
            if parse_swap_id(&utxo.swap_id)? != swap_id {
                return Err(Error::CoinshiftEscrowSwap { input });
            }
            Ok(Input {
                pointed: PointedOutput {
                    outpoint: to_outpoint(&utxo.outpoint)?,
                    output: Output {
                        address: parse_address_bytes(&utxo.address)?,
                        content: OutputContent::SwapPending {
                            value: bitcoin::Amount::from_sat(utxo.value_sats),
                            swap_id: swap_id.0,
                        },
                    },
                },
                key: key.clone(),
                signer,
            })
        })
        .collect()
}

fn input_sats(inputs: &[Input]) -> Result<u64, Error> {
    sum_sats(
        inputs
            .iter()
            .map(|input| input.pointed.output.get_value().to_sat()),
    )
}

/// Add a change output if the inputs hold more than `needed_sats`.
fn push_change(
    inputs: &[Input],
    outputs: &mut Vec<Output>,
    needed_sats: u64,
    change_address: Address,
) -> Result<(), Error> {
    let available_sats = input_sats(inputs)?;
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
    Ok(())
}

fn authorize(
    inputs: &[Input],
    outputs: Vec<Output>,
    data: TxData,
) -> Result<AuthorizedTransaction, Error> {
    let transaction = Transaction {
        inputs: inputs
            .iter()
            .map(|input| (input.pointed.outpoint, hash(&input.pointed)))
            .collect::<Vec<_>>()
            .into(),
        // The node replaces the proof in `submit_transaction`.
        proof: Default::default(),
        outputs: outputs.into(),
        data,
    };
    let signers: Vec<(Address, &SigningKey)> = inputs
        .iter()
        .map(|input| (input.signer, &input.key))
        .collect();
    Ok(authorization::authorize(
        rand::rng(),
        &signers,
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
    let inputs = own_inputs(seed, utxos)?;
    let needed_sats = sum_sats(
        recipients
            .iter()
            .map(|recipient| recipient.value_sats)
            .chain([fee_sats]),
    )?;
    let mut outputs = recipients
        .iter()
        .map(|recipient| {
            Ok(Output {
                address: parse_address_bytes(&recipient.address)?,
                content: OutputContent::Value(bitcoin::Amount::from_sat(recipient.value_sats)),
            })
        })
        .collect::<Result<Vec<_>, Error>>()?;
    push_change(
        &inputs,
        &mut outputs,
        needed_sats,
        parse_address_bytes(change_address)?,
    )?;
    authorize(&inputs, outputs, TxData::Regular)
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
    let inputs = own_inputs(seed, utxos)?;
    let needed_sats = sum_sats([
        withdrawal.amount_sats,
        withdrawal.mainchain_fee_sats,
        withdrawal.fee_sats,
    ])?;
    let mut outputs = vec![Output {
        address: change_address,
        content: OutputContent::Withdrawal {
            value: bitcoin::Amount::from_sat(withdrawal.amount_sats),
            main_fee: bitcoin::Amount::from_sat(withdrawal.mainchain_fee_sats),
            main_address,
        },
    }];
    push_change(&inputs, &mut outputs, needed_sats, change_address)?;
    authorize(&inputs, outputs, TxData::Regular)
}

/// An open swap of ECX for an L1 payment.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SwapCreate {
    /// L1 address on `network` that the swap filler pays
    pub l1_recipient_address: String,
    pub l1_amount_sats: u64,
    /// ECX that the swap locks for the filler
    pub l2_amount_sats: u64,
    /// L1 confirmations before a claim. Unset for the parent chain default.
    #[serde(default)]
    pub required_confirmations: Option<u32>,
    pub fee_sats: u64,
    #[serde(with = "serde_bytes")]
    pub change_address: Vec<u8>,
}

pub struct CreatedSwap {
    pub swap_id: SwapId,
    pub transaction: AuthorizedTransaction,
}

/// The creator is the address of the first input, as the node computes the swap ID.
pub fn swap_create(
    seed: &Seed,
    network: Network,
    utxos: &[Utxo],
    swap: &SwapCreate,
) -> Result<CreatedSwap, Error> {
    let parent_chain = parent_chain(network)?;
    bitcoin::Address::from_str(&swap.l1_recipient_address)?
        .require_network(parent_chain.to_bitcoin_network())
        .map_err(Error::AddressNetwork)?;
    if swap.l2_amount_sats == 0 {
        return Err(Error::CoinshiftSwapAmount);
    }
    let change_address = parse_address_bytes(&swap.change_address)?;
    let inputs = own_inputs(seed, utxos)?;
    let creator = inputs[0].pointed.output.address;
    let l1_amount = bitcoin::Amount::from_sat(swap.l1_amount_sats);
    let swap_id = SwapId::from_l2_to_l1(&swap.l1_recipient_address, l1_amount, &creator, None);
    let mut outputs = vec![Output {
        address: creator,
        content: OutputContent::SwapPending {
            value: bitcoin::Amount::from_sat(swap.l2_amount_sats),
            swap_id: swap_id.0,
        },
    }];
    push_change(
        &inputs,
        &mut outputs,
        sum_sats([swap.l2_amount_sats, swap.fee_sats])?,
        change_address,
    )?;
    let data = TxData::SwapCreate {
        swap_id: swap_id.0,
        parent_chain,
        l1_txid_bytes: vec![0; 32],
        required_confirmations: swap
            .required_confirmations
            .unwrap_or_else(|| parent_chain.default_confirmations()),
        l2_recipient: None,
        l2_amount: swap.l2_amount_sats,
        l1_recipient_address: swap.l1_recipient_address.clone(),
        l1_amount: swap.l1_amount_sats,
    };
    Ok(CreatedSwap {
        swap_id,
        transaction: authorize(&inputs, outputs, data)?,
    })
}

/// A reservation of an open swap for `claimer`.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SwapAccept {
    #[serde(with = "serde_bytes")]
    pub swap_id: Vec<u8>,
    /// An input must belong to this address
    #[serde(with = "serde_bytes")]
    pub claimer: Vec<u8>,
    pub fee_sats: u64,
    #[serde(with = "serde_bytes")]
    pub change_address: Vec<u8>,
}

pub fn swap_accept(
    seed: &Seed,
    utxos: &[Utxo],
    accept: &SwapAccept,
) -> Result<AuthorizedTransaction, Error> {
    let swap_id = parse_swap_id(&accept.swap_id)?;
    let claimer = parse_address_bytes(&accept.claimer)?;
    let change_address = parse_address_bytes(&accept.change_address)?;
    let inputs = own_inputs(seed, utxos)?;
    if !inputs
        .iter()
        .any(|input| input.pointed.output.address == claimer)
    {
        return Err(Error::CoinshiftClaimerInput);
    }
    let mut outputs = Vec::new();
    push_change(&inputs, &mut outputs, accept.fee_sats, change_address)?;
    authorize(
        &inputs,
        outputs,
        TxData::SwapAccept {
            swap_id: swap_id.0,
            l2_claimer_address: claimer,
        },
    )
}

/// A claim of the escrow of a swap, with the proof of the L1 payment.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SwapClaim {
    #[serde(with = "serde_bytes")]
    pub swap_id: Vec<u8>,
    /// The address that the L1 payment commits to. It receives the escrow.
    #[serde(with = "serde_bytes")]
    pub claimer: Vec<u8>,
    /// Position of `claimer` in `WalletView.coinshift_addresses`
    pub claimer_address_index: u32,
    /// Consensus-encoded `MerkleBlock` of the payment, as `gettxoutproof` returns it
    #[serde(with = "serde_bytes")]
    pub merkle_block: Vec<u8>,
    /// Consensus-encoded L1 payment
    #[serde(with = "serde_bytes")]
    pub raw_tx: Vec<u8>,
}

/// The node lets any key sign a `SwapPending` input of a claim, so the claimer key signs each one.
pub fn swap_claim(
    seed: &Seed,
    escrow: &[EscrowUtxo],
    claim: &SwapClaim,
) -> Result<AuthorizedTransaction, Error> {
    let swap_id = parse_swap_id(&claim.swap_id)?;
    let claimer = parse_address_bytes(&claim.claimer)?;
    let key = signing_key(seed, claim.claimer_address_index)?;
    if key_address(&key) != claimer {
        return Err(Error::CoinshiftClaimerKey);
    }
    let payment: bitcoin::Transaction = bitcoin::consensus::deserialize(&claim.raw_tx)?;
    if l1_proof::find_commitment(&payment) != Some((swap_id, claimer)) {
        return Err(Error::CoinshiftCommitment);
    }
    let inputs = escrow_inputs(escrow, swap_id, &key)?;
    let outputs = vec![Output {
        address: claimer,
        content: OutputContent::Value(bitcoin::Amount::from_sat(input_sats(&inputs)?)),
    }];
    let proof = L1PaymentProof::new(claim.merkle_block.clone(), claim.raw_tx.clone());
    authorize(
        &inputs,
        outputs,
        TxData::SwapClaim {
            swap_id: swap_id.0,
            l2_claimer_address: Some(claimer),
            proof_data: Some(proof.to_bytes()),
        },
    )
}

/// A cancel of an open swap that nobody reserved. It takes all of the escrow back.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SwapCancel {
    #[serde(with = "serde_bytes")]
    pub swap_id: Vec<u8>,
    /// Position of the swap creator in `WalletView.coinshift_addresses`
    pub creator_address_index: u32,
    pub fee_sats: u64,
    /// Receives the escrow less the fee
    #[serde(with = "serde_bytes")]
    pub refund_address: Vec<u8>,
}

/// `escrow` must hold each `SwapPending` output of the swap.
pub fn swap_cancel(
    seed: &Seed,
    escrow: &[EscrowUtxo],
    cancel: &SwapCancel,
) -> Result<AuthorizedTransaction, Error> {
    let swap_id = parse_swap_id(&cancel.swap_id)?;
    let refund_address = parse_address_bytes(&cancel.refund_address)?;
    let key = signing_key(seed, cancel.creator_address_index)?;
    let inputs = escrow_inputs(escrow, swap_id, &key)?;
    if let Some(input) = inputs
        .iter()
        .position(|input| input.pointed.output.address != input.signer)
    {
        return Err(Error::CoinshiftEscrowCreator { input });
    }
    let mut outputs = Vec::new();
    push_change(&inputs, &mut outputs, cancel.fee_sats, refund_address)?;
    authorize(&inputs, outputs, TxData::SwapCancel { swap_id: swap_id.0 })
}

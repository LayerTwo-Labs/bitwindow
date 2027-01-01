use std::{
    collections::{BTreeMap, HashSet},
    str::FromStr as _,
};

use bitcoin::hashes::Hash as _;
use serde::{Deserialize, Serialize};
use truthcoin_dc_types::{
    Address, Authorization, AuthorizedTransaction, BallotItem, BlockHash, ClaimDecisionPayload,
    GetValue as _, M6id, MerkleRoot, Output, OutputContent, PointedOutput, RevealBallot,
    ShareDelta, THIS_SIDECHAIN, Transaction, TxData, VerifyingKey, Votecoin,
    authorization::{self, SigningKey},
    bip32,
    decision::DecisionId,
    fee::{self, MIN_FEERATE_SATS_PER_BYTE},
    hash,
    market::{
        self, DEFAULT_MARKET_BETA, DimensionSpec, MarketId, generate_listing_pool_address,
        generate_market_treasury_address,
    },
    math::{
        markets::market_storage_fee,
        safe_math::{Rounding, to_sats},
        trading,
    },
    transaction::OutPoint,
    tx_pow::{TxPowConfig, serialize_trade_for_pow},
};

use crate::{Error, connect, keys::Seed, network::Network};

fn root_key(root: &[u8], key_index: u32) -> Result<SigningKey, Error> {
    Ok(bip32::derive_signing_key(root, key_index)?)
}

fn signing_key(seed: &Seed, key_index: u32) -> Result<SigningKey, Error> {
    root_key(seed.as_slice(), key_index)
}

fn key_address(key: &SigningKey) -> Address {
    authorization::get_address(&VerifyingKey::from(key))
}

/// Truthcoin address of key `key_index` of `root`.
pub fn root_address(root: &[u8], key_index: u32) -> Result<Address, Error> {
    Ok(key_address(&root_key(root, key_index)?))
}

/// Truthcoin address of the node wallet key at `key_index`. Index 0 is the voter address.
pub fn address(seed: &Seed, key_index: u32) -> Result<Address, Error> {
    Ok(key_address(&signing_key(seed, key_index)?))
}

pub fn parse_address_bytes(bytes: &[u8]) -> Result<Address, Error> {
    let bytes: [u8; 20] = bytes
        .try_into()
        .map_err(|_| Error::TruthcoinAddressLength(bytes.len()))?;
    Ok(Address(bytes))
}

fn hash32(field: &'static str, bytes: &[u8]) -> Result<[u8; 32], Error> {
    bytes.try_into().map_err(|_| Error::HashLength {
        field,
        len: bytes.len(),
    })
}

fn market_id(bytes: &[u8]) -> Result<MarketId, Error> {
    let bytes: [u8; 6] = bytes
        .try_into()
        .map_err(|_| Error::TruthcoinMarketIdLength(bytes.len()))?;
    Ok(MarketId::new(bytes))
}

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OutPointRef {
    #[serde(with = "serde_bytes")]
    pub txid: Vec<u8>,
    pub vout: u32,
}

/// Outpoint of a Truthcoin output that a key can spend. Hashes are in internal byte order.
#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TruthcoinOutPoint {
    Regular(OutPointRef),
    Coinbase(OutPointRef),
    Deposit(OutPointRef),
    #[serde(rename_all = "camelCase")]
    Payout {
        #[serde(with = "serde_bytes")]
        hash: Vec<u8>,
        vout: u32,
    },
    #[serde(rename_all = "camelCase")]
    UnsuccessfulWithdrawal {
        #[serde(with = "serde_bytes")]
        m6id: Vec<u8>,
        height: u32,
        vout: u32,
    },
}

impl TruthcoinOutPoint {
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
            Self::Payout { hash, vout } => OutPoint::Payout {
                hash: MerkleRoot::from(hash32("hash", hash)?),
                vout: *vout,
            },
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

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Utxo {
    pub outpoint: TruthcoinOutPoint,
    #[serde(with = "serde_bytes")]
    pub address: Vec<u8>,
    /// With `withdrawal`, the payout and the mainchain fee, as `web.v1.Utxo.value_sats`
    pub value_sats: u64,
    /// Node wallet key index of `address`
    pub key_index: u32,
    /// Set for a coin at key `key_index` of a site
    #[serde(default)]
    pub site_origin: Option<String>,
    /// Sidechain slot of the site key
    #[serde(default)]
    pub site_slot: Option<u32>,
    #[serde(default)]
    pub withdrawal: Option<UtxoWithdrawal>,
    /// The input of a signed reveal. A buy spends it only when no other coin can pay.
    #[serde(default)]
    pub held: bool,
}

impl Utxo {
    fn pointed(&self) -> Result<PointedOutput, Error> {
        Ok(PointedOutput {
            outpoint: self.outpoint.to_outpoint()?,
            output: Output {
                address: parse_address_bytes(&self.address)?,
                content: self.content()?,
            },
        })
    }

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

/// Where a funded transaction's change goes
#[derive(Clone, Copy)]
enum Change {
    /// No change output: the node pays the change of a trade or an amplify beta
    Settled,
    To(Address),
}

/// How a funded transaction pays its miner
#[derive(Clone, Copy)]
enum Fee {
    /// `fee_rate` sat/byte of its size
    Rate(u64),
    /// The consensus fee of a trade or an amplify beta transaction
    Trade,
}

impl Fee {
    fn rate(fee_rate: u64) -> Result<Self, Error> {
        if fee_rate < MIN_FEERATE_SATS_PER_BYTE {
            return Err(Error::FeeRateBelowMinimum {
                fee_rate,
                min: MIN_FEERATE_SATS_PER_BYTE,
            });
        }
        Ok(Self::Rate(fee_rate))
    }

    fn of(self, tx: &Transaction, actor_proof: bool) -> Result<u64, Error> {
        match self {
            Self::Rate(fee_rate) => fee::tx_size(tx, actor_proof)?
                .checked_mul(fee_rate)
                .ok_or(Error::AmountOverflow),
            Self::Trade => Ok(fee::trade_miner_fee(tx, actor_proof)?.to_sat()),
        }
    }

    /// Change below this costs more to spend than it holds
    fn dust(self) -> Result<u64, Error> {
        match self {
            Self::Rate(fee_rate) => {
                let change = OutPoint::Regular {
                    txid: [0; 32].into(),
                    vout: 0,
                };
                fee::input_size(&change)?
                    .checked_mul(fee_rate)
                    .ok_or(Error::AmountOverflow)
            }
            Self::Trade => Ok(0),
        }
    }
}

/// The key that signs for `actor` when no input belongs to it
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Actor {
    pub key_index: u32,
}

struct Input {
    pointed: PointedOutput,
    key: SigningKey,
}

fn inputs(seed: &Seed, utxos: &[Utxo]) -> Result<Vec<Input>, Error> {
    utxos
        .iter()
        .enumerate()
        .map(|(input, utxo)| {
            let pointed = utxo.pointed()?;
            let key = match &utxo.site_origin {
                None => signing_key(seed, utxo.key_index)?,
                Some(origin) => {
                    let root = connect::site_coin_root(seed, origin, utxo.site_slot, input)?;
                    root_key(root.as_slice(), utxo.key_index)?
                }
            };
            if key_address(&key) != pointed.output.address {
                return Err(Error::TruthcoinAddressMismatch { input });
            }
            Ok(Input { pointed, key })
        })
        .collect()
}

fn sum_sats(values: impl IntoIterator<Item = u64>) -> Result<u64, Error> {
    values.into_iter().try_fold(0u64, |total, value| {
        total.checked_add(value).ok_or(Error::AmountOverflow)
    })
}

fn unfunded_tx(inputs: &[Input], outputs: Vec<Output>, data: Option<TxData>) -> Transaction {
    Transaction {
        inputs: inputs
            .iter()
            .map(|input| (input.pointed.outpoint, hash(&input.pointed)))
            .collect::<Vec<_>>()
            .into(),
        // The node replaces the proof in `submit_transaction`.
        proof: Default::default(),
        outputs: outputs.into(),
        data,
    }
}

/// A transaction that `build` makes from the first of `inputs` that pay `cost` and the
/// miner fee, as the node wallet funds one
fn fund<T>(
    inputs: Vec<Input>,
    cost: u64,
    change: Change,
    fee: Fee,
    build: impl Fn(&[Input]) -> Result<(Transaction, T), Error>,
) -> Result<(Transaction, Vec<Input>, T), Error> {
    let dust = fee.dust()?;
    let mut needed_sats = cost;
    for count in 1..=inputs.len() {
        let selected = &inputs[..count];
        let available_sats = sum_sats(
            selected
                .iter()
                .map(|input| input.pointed.output.get_value().to_sat()),
        )?;
        let Some(excess) = available_sats.checked_sub(cost) else {
            continue;
        };
        let (mut tx, extra) = build(selected)?;
        let input_addresses: HashSet<Address> = selected
            .iter()
            .map(|input| input.pointed.output.address)
            .collect();
        let actor_proof = authorization::actor_to_prove(&tx, &input_addresses).is_some();
        if let Change::To(address) = change {
            let mut with_change = tx.clone();
            with_change.outputs.0.push(Output {
                address,
                content: OutputContent::Value(bitcoin::Amount::ZERO),
            });
            let fee_with_change = fee.of(&with_change, actor_proof)?;
            if let Some(value) = excess
                .checked_sub(fee_with_change)
                .filter(|value| *value > dust)
            {
                tx.outputs.0.push(Output {
                    address,
                    content: OutputContent::Value(bitcoin::Amount::from_sat(value)),
                });
                return Ok((tx, inputs.into_iter().take(count).collect(), extra));
            }
        }
        let fee_without_change = fee.of(&tx, actor_proof)?;
        if excess >= fee_without_change {
            return Ok((tx, inputs.into_iter().take(count).collect(), extra));
        }
        needed_sats = cost
            .checked_add(fee_without_change)
            .ok_or(Error::AmountOverflow)?;
    }
    Err(Error::InsufficientFunds {
        available_sats: sum_sats(
            inputs
                .iter()
                .map(|input| input.pointed.output.get_value().to_sat()),
        )?,
        needed_sats,
    })
}

/// Sign each input of `tx`, and the actor proof if no input belongs to the actor.
fn sign(
    seed: &Seed,
    tx: Transaction,
    inputs: &[Input],
    actor: Option<Actor>,
) -> Result<AuthorizedTransaction, Error> {
    let input_addresses: HashSet<Address> = inputs
        .iter()
        .map(|input| input.pointed.output.address)
        .collect();
    let actor_proof = match authorization::actor_to_prove(&tx, &input_addresses) {
        None => None,
        Some(actor_address) => {
            let actor = actor.ok_or(Error::TruthcoinActorKey)?;
            let key = signing_key(seed, actor.key_index)?;
            if key_address(&key) != actor_address {
                return Err(Error::TruthcoinActorKey);
            }
            Some(Box::new(Authorization {
                verifying_key: VerifyingKey::from(&key),
                signature: authorization::sign_tx(rand::rng(), &key, &tx)?,
            }))
        }
    };
    let addresses_signing_keys: Vec<(Address, &SigningKey)> = inputs
        .iter()
        .map(|input| (input.pointed.output.address, &input.key))
        .collect();
    let mut authorized = authorization::authorize(rand::rng(), &addresses_signing_keys, tx)?;
    authorized.actor_proof = actor_proof;
    Ok(authorized)
}

fn funded(
    seed: &Seed,
    utxos: &[Utxo],
    cost: u64,
    change: Change,
    fee: Fee,
    actor: Option<Actor>,
    build: impl Fn(&[Input]) -> Result<Transaction, Error>,
) -> Result<AuthorizedTransaction, Error> {
    let (tx, inputs, ()) = fund(inputs(seed, utxos)?, cost, change, fee, |inputs| {
        Ok((build(inputs)?, ()))
    })?;
    sign(seed, tx, &inputs, actor)
}

fn value_outputs(recipients: &[Recipient]) -> Result<Vec<Output>, Error> {
    recipients
        .iter()
        .map(|recipient| {
            Ok(Output {
                address: parse_address_bytes(&recipient.address)?,
                content: OutputContent::Value(bitcoin::Amount::from_sat(recipient.value_sats)),
            })
        })
        .collect()
}

pub fn transfer(
    seed: &Seed,
    utxos: &[Utxo],
    recipients: &[Recipient],
    fee_rate: u64,
    change_address: &[u8],
) -> Result<AuthorizedTransaction, Error> {
    if recipients.is_empty() {
        return Err(Error::NoRecipients);
    }
    let outputs = value_outputs(recipients)?;
    let cost = sum_sats(recipients.iter().map(|recipient| recipient.value_sats))?;
    funded(
        seed,
        utxos,
        cost,
        Change::To(parse_address_bytes(change_address)?),
        Fee::rate(fee_rate)?,
        None,
        |inputs| Ok(unfunded_tx(inputs, outputs.clone(), None)),
    )
}

/// The miner fee of [`transfer`] to one recipient, with no seed.
pub fn transfer_fee(
    utxos: &[Utxo],
    recipient: Recipient,
    fee_rate: u64,
    change_address: &[u8],
) -> Result<u64, Error> {
    // The fee depends on sizes, so this key signs nothing.
    let key = root_key(&[7; 32], 0)?;
    let inputs = utxos
        .iter()
        .map(|utxo| {
            Ok(Input {
                pointed: utxo.pointed()?,
                key: key.clone(),
            })
        })
        .collect::<Result<Vec<_>, Error>>()?;
    let cost = recipient.value_sats;
    let outputs = value_outputs(&[recipient])?;
    let (tx, inputs, ()) = fund(
        inputs,
        cost,
        Change::To(parse_address_bytes(change_address)?),
        Fee::rate(fee_rate)?,
        |inputs| Ok((unfunded_tx(inputs, outputs.clone(), None), ())),
    )?;
    let in_sats = sum_sats(
        inputs
            .iter()
            .map(|input| input.pointed.output.get_value().to_sat()),
    )?;
    let out_sats = sum_sats(tx.outputs.iter().map(|output| output.get_value().to_sat()))?;
    in_sats.checked_sub(out_sats).ok_or(Error::AmountOverflow)
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Withdrawal {
    /// L1 address on `network`
    pub mainchain_address: String,
    pub amount_sats: u64,
    pub mainchain_fee_sats: u64,
    pub fee_rate: u64,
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
    let output = Output {
        address: change_address,
        content: OutputContent::Withdrawal {
            value: bitcoin::Amount::from_sat(withdrawal.amount_sats),
            main_fee: bitcoin::Amount::from_sat(withdrawal.mainchain_fee_sats),
            main_address,
        },
    };
    let cost = output.get_value().to_sat();
    funded(
        seed,
        utxos,
        cost,
        Change::To(change_address),
        Fee::rate(withdrawal.fee_rate)?,
        None,
        |inputs| Ok(unfunded_tx(inputs, vec![output.clone()], None)),
    )
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Leg {
    pub outcome_index: u32,
    pub shares: i64,
}

impl From<&Leg> for ShareDelta {
    fn from(leg: &Leg) -> Self {
        Self {
            outcome_index: leg.outcome_index,
            shares: leg.shares,
        }
    }
}

fn share_deltas(legs: &[Leg]) -> Vec<ShareDelta> {
    legs.iter().map(ShareDelta::from).collect()
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TradeQuote {
    pub buy_cost_sats: u64,
    pub sell_gross_sats: u64,
    pub fee_sats: u64,
    /// What the trader pays the market, or receives when negative
    pub net_cost_sats: i64,
    pub new_shares: Vec<i64>,
}

/// LMSR cost of moving a market's `shares` by `legs`, with the node's rounding and fee.
pub fn trade_quote(
    shares: &[i64],
    beta: f64,
    trading_fee: f64,
    legs: &[Leg],
) -> Result<TradeQuote, Error> {
    let shares = ndarray::Array1::from_vec(shares.to_vec());
    let quote = trading::quote_trade(&shares, &share_deltas(legs), beta, trading_fee)?;
    Ok(TradeQuote {
        buy_cost_sats: quote.buy_cost_sats,
        sell_gross_sats: quote.sell_gross_sats,
        fee_sats: quote.fee_sats,
        net_cost_sats: quote.net_cost_sats,
        new_shares: quote.new_shares.to_vec(),
    })
}

#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TxPow {
    pub hash_selector: u8,
    pub ordering: u8,
    pub difficulty: u8,
}

impl From<TxPow> for TxPowConfig {
    fn from(pow: TxPow) -> Self {
        Self {
            hash_selector: pow.hash_selector,
            ordering: pow.ordering,
            difficulty: pow.difficulty,
        }
    }
}

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Trade {
    #[serde(with = "serde_bytes")]
    pub market_id: Vec<u8>,
    pub legs: Vec<Leg>,
    #[serde(with = "serde_bytes")]
    pub trader: Vec<u8>,
    /// Most the trader pays, or the least it accepts when negative
    pub max_cost: i64,
    /// Sidechain block hash, in internal byte order, at most 10 blocks below the tip
    #[serde(with = "serde_bytes")]
    pub prev_block_hash: Vec<u8>,
    /// Required when the market has a TX-PoW difficulty
    pub tx_pow_nonce: Option<u64>,
}

struct TradeData {
    market_id: MarketId,
    deltas: Vec<ShareDelta>,
    trader: Address,
    prev_block_hash: BlockHash,
}

impl Trade {
    fn data(&self) -> Result<TradeData, Error> {
        Ok(TradeData {
            market_id: market_id(&self.market_id)?,
            deltas: share_deltas(&self.legs),
            trader: parse_address_bytes(&self.trader)?,
            prev_block_hash: BlockHash(hash32("prevBlockHash", &self.prev_block_hash)?),
        })
    }
}

/// First nonce in `start..start + count` that meets `pow` for `trade`, if any.
pub fn trade_pow_nonce(
    trade: &Trade,
    pow: TxPow,
    start: u64,
    count: u64,
) -> Result<Option<u64>, Error> {
    let config = TxPowConfig::from(pow);
    if !config.validate() || !config.is_enabled() {
        return Err(Error::TruthcoinTxPow);
    }
    let data = trade.data()?;
    let pow_data = serialize_trade_for_pow(
        data.market_id.as_bytes(),
        &data.deltas,
        &data.trader,
        trade.max_cost,
        &data.prev_block_hash,
    );
    let end = start.saturating_add(count);
    Ok((start..end).find(|&nonce| config.verify(&pow_data, nonce)))
}

impl Trade {
    fn tx_data(&self) -> Result<(TxData, Address), Error> {
        let TradeData {
            market_id,
            deltas,
            trader,
            prev_block_hash,
        } = self.data()?;
        trading::check_deltas(&deltas, usize::MAX)?;
        let data = TxData::Trade {
            market_id,
            deltas,
            trader,
            max_cost: self.max_cost,
            tx_pow_nonce: self.tx_pow_nonce,
            prev_block_hash,
        };
        Ok((data, trader))
    }

    fn cost(&self) -> u64 {
        self.max_cost.max(0).unsigned_abs()
    }
}

fn signed_trade(
    seed: &Seed,
    utxos: &[Utxo],
    data: &TxData,
    cost: u64,
    actor: Option<Actor>,
) -> Result<AuthorizedTransaction, Error> {
    funded(
        seed,
        utxos,
        cost,
        Change::Settled,
        Fee::Trade,
        actor,
        |inputs| Ok(unfunded_tx(inputs, Vec::new(), Some(data.clone()))),
    )
}

/// Signed trade. A sell from a trader with no input needs `actor`, the trader's key.
pub fn trade(
    seed: &Seed,
    utxos: &[Utxo],
    trade: &Trade,
    actor: Option<Actor>,
) -> Result<AuthorizedTransaction, Error> {
    let (data, _) = trade.tx_data()?;
    signed_trade(seed, utxos, &data, trade.cost(), actor)
}

/// A signed buy that spends one output of exactly its max cost and miner fee
#[derive(Debug)]
pub enum Buy {
    /// `split` pays that output, and `trade` spends it
    Split {
        split: Box<AuthorizedTransaction>,
        trade: AuthorizedTransaction,
    },
    /// `trade` spends the coin at index `coin`, which holds that output already
    Exact {
        coin: usize,
        trade: AuthorizedTransaction,
    },
}

/// Signed buy that spends one output of exactly its max cost and miner fee, so that no change
/// waits for the block that settles it. Without such a coin, a transfer at `fee_rate` from `utxos`
/// pays that output to the trader, the key `trader_key_index`, and its change pays the next buy
/// before that block.
pub fn buy(
    seed: &Seed,
    utxos: &[Utxo],
    trade: &Trade,
    trader_key_index: u32,
    fee_rate: u64,
    change_address: &[u8],
) -> Result<Buy, Error> {
    let (data, trader) = trade.tx_data()?;
    let cost = trade.cost();
    let probe = Transaction {
        inputs: vec![(
            OutPoint::Regular {
                txid: [0; 32].into(),
                vout: 0,
            },
            Default::default(),
        )]
        .into(),
        proof: Default::default(),
        outputs: Vec::new().into(),
        data: Some(data.clone()),
    };
    let input_sats = cost
        .checked_add(fee::trade_miner_fee(&probe, false)?.to_sat())
        .ok_or(Error::AmountOverflow)?;
    let exact = |held: bool| -> Result<Option<Buy>, Error> {
        let Some(coin) = utxos.iter().position(|utxo| {
            utxo.held == held && utxo.withdrawal.is_none() && utxo.value_sats == input_sats
        }) else {
            return Ok(None);
        };
        Ok(Some(Buy::Exact {
            coin,
            trade: signed_trade(seed, &utxos[coin..=coin], &data, cost, None)?,
        }))
    };
    let split = |coins: &[Utxo]| -> Result<Buy, Error> {
        let split = transfer(
            seed,
            coins,
            &[Recipient {
                address: trader.0.to_vec(),
                value_sats: input_sats,
            }],
            fee_rate,
            change_address,
        )?;
        let input = Utxo {
            outpoint: TruthcoinOutPoint::Regular(OutPointRef {
                txid: split.transaction.txid().0.to_vec(),
                vout: 0,
            }),
            address: trader.0.to_vec(),
            value_sats: input_sats,
            key_index: trader_key_index,
            site_origin: None,
            site_slot: None,
            withdrawal: None,
            held: false,
        };
        let trade = signed_trade(seed, &[input], &data, cost, None)?;
        Ok(Buy::Split {
            split: Box::new(split),
            trade,
        })
    };
    if let Some(buy) = exact(false)? {
        return Ok(buy);
    }
    let unheld: Vec<Utxo> = utxos.iter().filter(|utxo| !utxo.held).cloned().collect();
    match split(&unheld) {
        Err(Error::InsufficientFunds { .. }) => {}
        res => return res,
    }
    if let Some(buy) = exact(true)? {
        return Ok(buy);
    }
    split(utxos)
}

/// Miner fees of the buy that [`buy`] signs with these coins
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BuyFees {
    pub trade_fee_sats: u64,
    /// Zero when a coin holds the exact input
    pub split_fee_sats: u64,
}

/// The miner fees of [`buy`] with `utxos`, with no seed. Fees depend on sizes, and a key of
/// another seed signs a transaction of the same size.
pub fn buy_fees(utxos: &[Utxo], trade: &Trade, fee_rate: u64) -> Result<BuyFees, Error> {
    let seed: Seed = zeroize::Zeroizing::new([7; 64]);
    let utxos = utxos
        .iter()
        .map(|utxo| {
            Ok(Utxo {
                address: address(&seed, utxo.key_index)?.0.to_vec(),
                site_origin: None,
                site_slot: None,
                ..utxo.clone()
            })
        })
        .collect::<Result<Vec<_>, Error>>()?;
    let trade = Trade {
        trader: address(&seed, 0)?.0.to_vec(),
        ..trade.clone()
    };
    let trade_fee = |tx: &AuthorizedTransaction| -> Result<u64, Error> {
        Ok(fee::trade_miner_fee(&tx.transaction, false)?.to_sat())
    };
    Ok(
        match buy(&seed, &utxos, &trade, 0, fee_rate, &address(&seed, 0)?.0)? {
            Buy::Exact { trade, .. } => BuyFees {
                trade_fee_sats: trade_fee(&trade)?,
                split_fee_sats: 0,
            },
            Buy::Split { split, trade } => {
                let spent: HashSet<OutPoint> = split
                    .transaction
                    .inputs
                    .iter()
                    .map(|(outpoint, _)| *outpoint)
                    .collect();
                let mut in_sats = 0;
                for utxo in &utxos {
                    if spent.contains(&utxo.outpoint.to_outpoint()?) {
                        in_sats = sum_sats([in_sats, utxo.value_sats])?;
                    }
                }
                let out_sats = sum_sats(
                    split
                        .transaction
                        .outputs
                        .iter()
                        .map(|output| output.get_value().to_sat()),
                )?;
                BuyFees {
                    trade_fee_sats: trade_fee(&trade)?,
                    split_fee_sats: in_sats.checked_sub(out_sats).ok_or(Error::AmountOverflow)?,
                }
            }
        },
    )
}

/// An output that a transaction spends
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SpentCoin {
    #[serde(with = "serde_bytes")]
    pub address: Vec<u8>,
    pub value_sats: u64,
}

/// The least change that the node pays the trader of a trade at the block that settles it: the
/// `coins` it spends, less its consensus miner fee and its max cost. None for a transaction that
/// is no trade.
pub fn trade_change(tx: &Transaction, coins: &[SpentCoin]) -> Result<Option<u64>, Error> {
    let Some(TxData::Trade { max_cost, .. }) = tx.data else {
        return Ok(None);
    };
    let addresses = coins
        .iter()
        .map(|coin| parse_address_bytes(&coin.address))
        .collect::<Result<HashSet<_>, _>>()?;
    let actor_proof = authorization::actor_to_prove(tx, &addresses).is_some();
    let fee = fee::trade_miner_fee(tx, actor_proof)?.to_sat();
    let input = sum_sats(coins.iter().map(|coin| coin.value_sats))?;
    let change = i128::from(input) - i128::from(fee) - i128::from(max_cost);
    Ok(Some(
        u64::try_from(change.max(0)).map_err(|_| Error::AmountOverflow)?,
    ))
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AmplifyBeta {
    #[serde(with = "serde_bytes")]
    pub market_id: Vec<u8>,
    pub amount_sats: u64,
    #[serde(with = "serde_bytes")]
    pub market_author: Vec<u8>,
}

/// Signed amplify beta. The market author's coins pay first: an input must belong to the author,
/// as in the node wallet.
pub fn amplify_beta(
    seed: &Seed,
    utxos: &[Utxo],
    amplify: &AmplifyBeta,
) -> Result<AuthorizedTransaction, Error> {
    if amplify.amount_sats == 0 {
        return Err(Error::TruthcoinAmplifyAmount);
    }
    let market_author = parse_address_bytes(&amplify.market_author)?;
    let data = TxData::AmplifyBeta {
        market_id: market_id(&amplify.market_id)?,
        amount: amplify.amount_sats,
        market_author,
    };
    let mut author_first = utxos.to_vec();
    author_first.sort_by_key(|utxo| utxo.address != market_author.0);
    funded(
        seed,
        &author_first,
        amplify.amount_sats,
        Change::Settled,
        Fee::Trade,
        None,
        |inputs| {
            if !inputs
                .iter()
                .any(|input| input.pointed.output.address == market_author)
            {
                return Err(Error::TruthcoinMarketAuthorInput);
            }
            Ok(unfunded_tx(inputs, Vec::new(), Some(data.clone())))
        },
    )
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Vote {
    #[serde(with = "serde_bytes")]
    pub decision_id: Vec<u8>,
    /// 0.0-1.0 for binary and scaled decisions, the option index for categorical ones
    pub value: f64,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Ballot {
    pub voter_key_index: u32,
    pub voting_period: u32,
    pub votes: Vec<Vote>,
}

fn ballot_items(votes: &[Vote]) -> Result<Vec<BallotItem>, Error> {
    votes
        .iter()
        .map(|vote| {
            let decision_id_bytes: [u8; 4] = vote
                .decision_id
                .as_slice()
                .try_into()
                .map_err(|_| Error::TruthcoinDecisionIdLength(vote.decision_id.len()))?;
            Ok(BallotItem {
                decision_id_bytes,
                vote_value: vote.value,
            })
        })
        .collect()
}

/// A voter transaction: its change goes back to the voter, and it proves the voter.
fn voter_tx(
    seed: &Seed,
    utxos: &[Utxo],
    voter_key_index: u32,
    data: TxData,
    cost: u64,
    fee_rate: u64,
) -> Result<AuthorizedTransaction, Error> {
    let voter = address(seed, voter_key_index)?;
    funded(
        seed,
        utxos,
        cost,
        Change::To(voter),
        Fee::rate(fee_rate)?,
        Some(Actor {
            key_index: voter_key_index,
        }),
        |inputs| Ok(unfunded_tx(inputs, Vec::new(), Some(data.clone()))),
    )
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SealedBallot {
    pub transaction: AuthorizedTransaction,
    /// Keep it: the reveal needs it
    #[serde(with = "serde_bytes")]
    pub salt: Vec<u8>,
}

pub fn seal_ballot(
    seed: &Seed,
    utxos: &[Utxo],
    ballot: &Ballot,
    fee_rate: u64,
) -> Result<SealedBallot, Error> {
    let mut salt = [0u8; 32];
    getrandom::fill(&mut salt).map_err(|_| Error::Random)?;
    let reveal = RevealBallot {
        voter: address(seed, ballot.voter_key_index)?,
        voting_period: ballot.voting_period,
        votes: ballot_items(&ballot.votes)?,
        salt,
    };
    let data = TxData::SubmitBallot {
        voter: reveal.voter,
        voting_period: reveal.voting_period,
        commitment: reveal.commitment(),
    };
    let transaction = voter_tx(seed, utxos, ballot.voter_key_index, data, 0, fee_rate)?;
    Ok(SealedBallot {
        transaction,
        salt: salt.to_vec(),
    })
}

pub fn reveal_ballot(
    seed: &Seed,
    utxos: &[Utxo],
    ballot: &Ballot,
    salt: &[u8],
    fee_rate: u64,
) -> Result<AuthorizedTransaction, Error> {
    let data = TxData::RevealBallot {
        voter: address(seed, ballot.voter_key_index)?,
        voting_period: ballot.voting_period,
        votes: ballot_items(&ballot.votes)?,
        salt: hash32("salt", salt)?,
    };
    voter_tx(seed, utxos, ballot.voter_key_index, data, 0, fee_rate)
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VotecoinTransfer {
    pub sender_key_index: u32,
    #[serde(with = "serde_bytes")]
    pub dest: Vec<u8>,
    /// Votecoin units; the supply is 1,000,000
    pub amount: u64,
}

pub fn transfer_votecoin(
    seed: &Seed,
    utxos: &[Utxo],
    transfer: &VotecoinTransfer,
    fee_rate: u64,
) -> Result<AuthorizedTransaction, Error> {
    let data = TxData::TransferReputation {
        sender: address(seed, transfer.sender_key_index)?,
        dest: parse_address_bytes(&transfer.dest)?,
        amount: Votecoin(transfer.amount),
    };
    voter_tx(seed, utxos, transfer.sender_key_index, data, 0, fee_rate)
}

fn listing_fee_outputs(listing_fees: &BTreeMap<u32, u64>) -> Vec<Output> {
    listing_fees
        .iter()
        .filter(|(_, sats)| **sats > 0)
        .map(|(&period, &sats)| Output {
            address: generate_listing_pool_address(period),
            content: OutputContent::ListingFees {
                period,
                amount: bitcoin::Amount::from_sat(sats),
            },
        })
        .collect()
}

/// Claim decisions in the node's JSON form, and the listing fee that each decision period's
/// pool is owed, from `decision_listing_fee`
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DecisionClaim {
    pub claims: ClaimDecisionPayload,
    pub listing_fees: BTreeMap<u32, u64>,
    pub fee_rate: u64,
    #[serde(with = "serde_bytes")]
    pub change_address: Vec<u8>,
}

pub fn claim_decision(
    seed: &Seed,
    utxos: &[Utxo],
    claim: &DecisionClaim,
) -> Result<AuthorizedTransaction, Error> {
    let outputs = listing_fee_outputs(&claim.listing_fees);
    let cost = sum_sats(claim.listing_fees.values().copied())?;
    let data = TxData::ClaimDecision(claim.claims.clone());
    funded(
        seed,
        utxos,
        cost,
        Change::To(parse_address_bytes(&claim.change_address)?),
        Fee::rate(claim.fee_rate)?,
        None,
        |inputs| Ok(unfunded_tx(inputs, outputs.clone(), Some(data.clone()))),
    )
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Dimension {
    Single(#[serde(with = "serde_bytes")] Vec<u8>),
    /// A categorical decision with `options` outcomes
    #[serde(rename_all = "camelCase")]
    Categorical {
        #[serde(with = "serde_bytes")]
        decision_id: Vec<u8>,
        options: usize,
    },
}

impl Dimension {
    fn spec(&self) -> Result<DimensionSpec, Error> {
        let decision_id = |bytes: &[u8]| -> Result<DecisionId, Error> {
            let bytes: [u8; 4] = bytes
                .try_into()
                .map_err(|_| Error::TruthcoinDecisionIdLength(bytes.len()))?;
            Ok(DecisionId::from_bytes(bytes)?)
        };
        Ok(match self {
            Self::Single(id) => DimensionSpec::Single(decision_id(id)?),
            Self::Categorical {
                decision_id: id, ..
            } => DimensionSpec::Categorical(decision_id(id)?),
        })
    }

    fn outcomes(&self) -> usize {
        match self {
            Self::Single(_) => 2,
            Self::Categorical { options, .. } => *options,
        }
    }
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CreateMarket {
    pub title: String,
    pub description: String,
    pub dimensions: Vec<Dimension>,
    /// Decisions claimed in the same transaction, in the node's JSON form
    pub new_claims: Vec<ClaimDecisionPayload>,
    /// LMSR beta. Give at most one of `beta` and `initial_liquidity_sats`.
    pub beta: Option<f64>,
    pub initial_liquidity_sats: Option<u64>,
    pub trading_fee: Option<f64>,
    pub step_fee_sats: Option<u64>,
    pub tx_pow: Option<TxPow>,
    pub listing_fees: BTreeMap<u32, u64>,
    pub fee_rate: u64,
    #[serde(with = "serde_bytes")]
    pub change_address: Vec<u8>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CreatedMarket {
    pub transaction: AuthorizedTransaction,
    #[serde(with = "serde_bytes")]
    pub market_id: Vec<u8>,
}

/// Signed market creation. The first input's address is the market author.
pub fn create_market(
    seed: &Seed,
    utxos: &[Utxo],
    create: &CreateMarket,
) -> Result<CreatedMarket, Error> {
    let dimension_specs = create
        .dimensions
        .iter()
        .map(Dimension::spec)
        .collect::<Result<Vec<_>, Error>>()?;
    let outcomes = create
        .dimensions
        .iter()
        .try_fold(1usize, |total, dimension| {
            total.checked_mul(dimension.outcomes())
        })
        .ok_or(Error::AmountOverflow)?;
    let treasury_sats = match (create.beta, create.initial_liquidity_sats) {
        (Some(_), Some(_)) => return Err(Error::TruthcoinBetaAndLiquidity),
        (Some(beta), None) => to_sats(
            trading::calculate_lmsr_liquidity(beta, outcomes),
            Rounding::Up,
        )?,
        (None, Some(liquidity)) => liquidity,
        (None, None) => to_sats(
            trading::calculate_lmsr_liquidity(DEFAULT_MARKET_BETA, outcomes),
            Rounding::Up,
        )?,
    };
    if treasury_sats == 0 {
        return Err(Error::TruthcoinTreasury);
    }
    let pool_outputs = listing_fee_outputs(&create.listing_fees);
    let cost = sum_sats(
        create
            .listing_fees
            .values()
            .copied()
            .chain([market_storage_fee(outcomes), treasury_sats]),
    )?;
    let (tx_pow_hash_selector, tx_pow_ordering, tx_pow_difficulty) = match create.tx_pow {
        Some(pow) => (
            Some(pow.hash_selector),
            Some(pow.ordering),
            Some(pow.difficulty),
        ),
        None => (None, None, None),
    };
    let (tx, inputs, market_id) = fund(
        inputs(seed, utxos)?,
        cost,
        Change::To(parse_address_bytes(&create.change_address)?),
        Fee::rate(create.fee_rate)?,
        |inputs| {
            let author = inputs
                .first()
                .ok_or(Error::NoInputs)?
                .pointed
                .output
                .address;
            let market_id = market::compute_market_id(
                &create.title,
                &create.description,
                &author,
                &dimension_specs,
            );
            let mut outputs = vec![Output {
                address: generate_market_treasury_address(&market_id),
                content: OutputContent::MarketFunds {
                    market_id: *market_id.as_bytes(),
                    amount: bitcoin::Amount::from_sat(treasury_sats),
                    is_fee: false,
                },
            }];
            outputs.extend(pool_outputs.iter().cloned());
            let data = TxData::CreateMarket {
                title: create.title.clone(),
                description: create.description.clone(),
                dimension_specs: dimension_specs.clone(),
                new_claims: create.new_claims.clone(),
                trading_fee: create.trading_fee,
                step_fee_sats: create.step_fee_sats,
                tx_pow_hash_selector,
                tx_pow_ordering,
                tx_pow_difficulty,
            };
            Ok((unfunded_tx(inputs, outputs, Some(data)), market_id))
        },
    )?;
    Ok(CreatedMarket {
        transaction: sign(seed, tx, &inputs, None)?,
        market_id: market_id.as_bytes().to_vec(),
    })
}

/// Deposit form `s13_<base58>_<checksum>` of a Truthcoin address.
pub fn deposit_address(address: &[u8]) -> Result<String, Error> {
    Ok(parse_address_bytes(address)?.format_for_deposit())
}

/// Address bytes of a base58 or deposit-form Truthcoin address.
pub fn parse_address(address: &str) -> Result<Address, Error> {
    let deposit_prefix = format!("s{THIS_SIDECHAIN}_");
    let Some(rest) = address.strip_prefix(&deposit_prefix) else {
        return Ok(Address::from_str(address)?);
    };
    let base58 = rest.split('_').next().unwrap_or_default();
    let parsed = Address::from_str(base58)?;
    if parsed.format_for_deposit() != address {
        return Err(Error::TruthcoinDepositAddress);
    }
    Ok(parsed)
}

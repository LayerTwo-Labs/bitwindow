use std::{
    net::{SocketAddrV4, SocketAddrV6},
    str::FromStr as _,
};

use bitcoin::hashes::Hash as _;
use plain_bitnames_types::{
    Address, Authorization, AuthorizedTransaction, BitName, BitNameDataUpdates,
    BitcoinOutputContent, Hash, M6id, MutableBitNameData, OutPoint, Output, OutputContent,
    THIS_SIDECHAIN, Transaction, TxData, Txid, Update,
    WithdrawalOutputContent as WithdrawalContent,
    authorization::{self, SigningKey, VerifyingKey},
    bip32,
    bitname_data::XPublicKey,
    ecies,
    keys::SecretKey,
    reservation,
};
use serde::Deserialize;

use crate::{
    Error, connect,
    keys::Seed,
    network::Network,
    thunder::{OutPointRef, ThunderOutPoint, hash32},
};

fn root_key(root: &[u8], key_index: u32) -> Result<SigningKey, Error> {
    Ok(bip32::derive_signing_key(root, key_index)?)
}

fn signing_key(seed: &Seed, key_index: u32) -> Result<SigningKey, Error> {
    root_key(seed.as_slice(), key_index)
}

/// Gives the BitNames transaction signing key of a key index.
pub trait KeySource {
    fn signing_key(&self, key_index: u32) -> Result<SigningKey, Error>;

    /// The key of site coin `input`, which pays the site at `origin`.
    fn site_key(&self, origin: &str, utxo: &Utxo, input: usize) -> Result<SigningKey, Error>;
}

impl KeySource for Seed {
    fn signing_key(&self, key_index: u32) -> Result<SigningKey, Error> {
        signing_key(self, key_index)
    }

    fn site_key(&self, origin: &str, utxo: &Utxo, input: usize) -> Result<SigningKey, Error> {
        let root = connect::site_coin_root(self, origin, utxo.site_slot, input)?;
        root_key(root.as_slice(), utxo.key_index)
    }
}

/// Signing keys of some key indexes, without the seed.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SigningKeys(pub Vec<IndexedKey>);

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IndexedKey {
    pub key_index: u32,
    #[serde(with = "serde_bytes")]
    pub key: Vec<u8>,
}

impl KeySource for SigningKeys {
    fn signing_key(&self, key_index: u32) -> Result<SigningKey, Error> {
        let k = self
            .0
            .iter()
            .find(|k| k.key_index == key_index)
            .ok_or(Error::BitNamesMissingKey(key_index))?;
        SigningKey::deserialize(&k.key).map_err(|_| Error::BitNamesMissingKey(key_index))
    }

    fn site_key(&self, _: &str, _: &Utxo, input: usize) -> Result<SigningKey, Error> {
        Err(Error::BitNamesSiteKey { input })
    }
}

/// The 32-byte signing keys of `key_indexes`.
pub fn signing_keys(seed: &Seed, key_indexes: &[u32]) -> Result<Vec<(u32, Vec<u8>)>, Error> {
    key_indexes
        .iter()
        .map(|&i| Ok((i, signing_key(seed, i)?.serialize())))
        .collect()
}

fn key_address(key: &SigningKey) -> Address {
    authorization::get_address(VerifyingKey::from(key))
}

/// BitNames address of key `key_index` of `root`.
pub fn root_address(root: &[u8], key_index: u32) -> Result<Address, Error> {
    Ok(key_address(&root_key(root, key_index)?))
}

/// BitNames address of transaction key `key_index`.
pub fn address(seed: &Seed, key_index: u32) -> Result<Address, Error> {
    Ok(key_address(&signing_key(seed, key_index)?))
}

/// 64 bytes: the encryption public key of `key_index`, then its chaincode.
pub fn encryption_xpubkey(seed: &Seed, key_index: u32) -> Result<[u8; 64], Error> {
    let xpk = bip32::derive_encryption_xpubkey(seed.as_slice(), key_index)?;
    Ok(xpubkey_bytes(&xpk))
}

fn xpubkey_bytes(xpk: &XPublicKey) -> [u8; 64] {
    let mut bytes = [0u8; 64];
    bytes[..32].copy_from_slice(xpk.pubkey.compress().0.as_bytes());
    bytes[32..].copy_from_slice(&xpk.chaincode);
    bytes
}

fn parse_xpubkey(bytes: &[u8]) -> Result<XPublicKey, Error> {
    let bytes: [u8; 64] = bytes
        .try_into()
        .map_err(|_| Error::BitNamesXpubkeyLength(bytes.len()))?;
    XPublicKey::try_from(bytes).map_err(|_| Error::BitNamesXpubkey)
}

pub fn parse_address_bytes(bytes: &[u8]) -> Result<Address, Error> {
    let bytes: [u8; 20] = bytes
        .try_into()
        .map_err(|_| Error::BitNamesAddressLength(bytes.len()))?;
    Ok(Address(bytes))
}

/// Deposit form `s2_<base58>_<checksum>` of a BitNames address.
pub fn deposit_address(address: &[u8]) -> Result<String, Error> {
    Ok(parse_address_bytes(address)?.format_for_deposit())
}

/// Address of a base58 or deposit-form BitNames address.
pub fn parse_address(address: &str) -> Result<Address, Error> {
    let deposit_prefix = format!("s{THIS_SIDECHAIN}_");
    let Some(rest) = address.strip_prefix(&deposit_prefix) else {
        return Ok(Address::from_str(address)?);
    };
    let base58 = rest.split('_').next().unwrap_or_default();
    let parsed = Address::from_str(base58)?;
    if parsed.format_for_deposit() != address {
        return Err(Error::BitNamesDepositAddress);
    }
    Ok(parsed)
}

/// Hash of a plaintext name, as the chain keys it.
pub fn name_hash(name: &str) -> Result<Hash, Error> {
    if name.is_empty() {
        return Err(Error::BitNamesEmptyName);
    }
    Ok(blake3::hash(name.as_bytes()).into())
}

fn ref_txid(r: &OutPointRef) -> Result<Txid, Error> {
    Ok(Txid(hash32("txid", &r.txid)?))
}

fn to_outpoint(outpoint: &ThunderOutPoint) -> Result<OutPoint, Error> {
    Ok(match outpoint {
        ThunderOutPoint::Regular(r) => OutPoint::Regular {
            txid: ref_txid(r)?,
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

/// A value output of the wallet.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Utxo {
    pub outpoint: ThunderOutPoint,
    #[serde(with = "serde_bytes")]
    pub address: Vec<u8>,
    pub value_sats: u64,
    pub key_index: u32,
    /// Set for a coin at key `key_index` of a site
    #[serde(default)]
    pub site_origin: Option<String>,
    /// Sidechain slot of the site key
    #[serde(default)]
    pub site_slot: Option<u32>,
}

/// An output of the wallet that holds a name.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NameUtxo {
    pub outpoint: ThunderOutPoint,
    #[serde(with = "serde_bytes")]
    pub address: Vec<u8>,
    pub key_index: u32,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Recipient {
    #[serde(with = "serde_bytes")]
    pub address: Vec<u8>,
    pub value_sats: u64,
    #[serde(default, with = "serde_bytes")]
    pub memo: Option<Vec<u8>>,
}

fn sum_sats(values: impl IntoIterator<Item = u64>) -> Result<u64, Error> {
    values.into_iter().try_fold(0u64, |total, value| {
        total.checked_add(value).ok_or(Error::AmountOverflow)
    })
}

fn value_output(address: Address, value_sats: u64) -> Output {
    Output::new(
        address,
        OutputContent::Bitcoin(BitcoinOutputContent(bitcoin::Amount::from_sat(value_sats))),
    )
}

struct Input {
    outpoint: OutPoint,
    address: Address,
    key: SigningKey,
}

fn input(
    key: SigningKey,
    index: usize,
    outpoint: &ThunderOutPoint,
    address: &[u8],
) -> Result<Input, Error> {
    let address = parse_address_bytes(address)?;
    if key_address(&key) != address {
        return Err(Error::BitNamesAddressMismatch { input: index });
    }
    Ok(Input {
        outpoint: to_outpoint(outpoint)?,
        address,
        key,
    })
}

fn value_inputs(keys: &impl KeySource, utxos: &[Utxo]) -> Result<(Vec<Input>, u64), Error> {
    if utxos.is_empty() {
        return Err(Error::NoInputs);
    }
    let inputs = utxos
        .iter()
        .enumerate()
        .map(|(i, u)| {
            let key = match &u.site_origin {
                None => keys.signing_key(u.key_index)?,
                Some(origin) => keys.site_key(origin, u, i)?,
            };
            input(key, i, &u.outpoint, &u.address)
        })
        .collect::<Result<Vec<_>, Error>>()?;
    let total = sum_sats(utxos.iter().map(|u| u.value_sats))?;
    Ok((inputs, total))
}

fn change(available_sats: u64, needed_sats: u64) -> Result<u64, Error> {
    available_sats
        .checked_sub(needed_sats)
        .ok_or(Error::InsufficientFunds {
            available_sats,
            needed_sats,
        })
}

fn authorize(inputs: &[Input], transaction: Transaction) -> Result<AuthorizedTransaction, Error> {
    let keys: Vec<(Address, &SigningKey)> = inputs.iter().map(|i| (i.address, &i.key)).collect();
    Ok(authorization::authorize(rand::rng(), &keys, transaction)?)
}

fn unsigned(inputs: &[Input], outputs: Vec<Output>, data: Option<TxData>) -> Transaction {
    let mut tx = Transaction::new(
        inputs.iter().map(|i| i.outpoint).collect::<Vec<_>>().into(),
        outputs.into(),
    );
    tx.data = data;
    tx
}

pub fn transfer(
    keys: &impl KeySource,
    utxos: &[Utxo],
    recipients: &[Recipient],
    fee_sats: u64,
    change_address: &[u8],
) -> Result<AuthorizedTransaction, Error> {
    if recipients.is_empty() {
        return Err(Error::NoRecipients);
    }
    let (inputs, available) = value_inputs(keys, utxos)?;
    let needed = sum_sats(recipients.iter().map(|r| r.value_sats).chain([fee_sats]))?;
    let change_sats = change(available, needed)?;
    let mut outputs = recipients
        .iter()
        .map(|r| {
            let mut output = value_output(parse_address_bytes(&r.address)?, r.value_sats);
            output.memo = r.memo.clone().unwrap_or_default();
            Ok(output)
        })
        .collect::<Result<Vec<_>, Error>>()?;
    if change_sats > 0 {
        outputs.push(value_output(
            parse_address_bytes(change_address)?,
            change_sats,
        ));
    }
    authorize(&inputs, unsigned(&inputs, outputs, None))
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
    let (inputs, available) = value_inputs(seed, utxos)?;
    let needed = sum_sats([
        withdrawal.amount_sats,
        withdrawal.mainchain_fee_sats,
        withdrawal.fee_sats,
    ])?;
    let change_sats = change(available, needed)?;
    let mut outputs = vec![Output::new(
        change_address,
        OutputContent::Withdrawal(WithdrawalContent {
            value: bitcoin::Amount::from_sat(withdrawal.amount_sats),
            main_fee: bitcoin::Amount::from_sat(withdrawal.mainchain_fee_sats),
            main_address,
        }),
    )];
    if change_sats > 0 {
        outputs.push(value_output(change_address, change_sats));
    }
    authorize(&inputs, unsigned(&inputs, outputs, None))
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Claim {
    pub name: String,
    /// Key of the owner. It receives the name and the change.
    pub key_index: u32,
    /// The fee of each of the two transactions.
    pub fee_sats: u64,
    /// The postage the registration sets. None sets no postage.
    pub paymail_fee_sats: Option<u64>,
}

#[derive(Debug)]
pub struct Claimed {
    pub name_hash: Hash,
    pub reservation: AuthorizedTransaction,
    pub registration: AuthorizedTransaction,
}

/// A reservation and the registration that spends it, signed together. The registration
/// sets the encryption key of `claim.key_index`.
pub fn claim(seed: &Seed, utxos: &[Utxo], claim: &Claim) -> Result<Claimed, Error> {
    let name_hash = name_hash(&claim.name)?;
    let owner_key = signing_key(seed, claim.key_index)?;
    let owner = key_address(&owner_key);
    let (inputs, available) = value_inputs(seed, utxos)?;
    let fees = sum_sats([claim.fee_sats, claim.fee_sats])?;
    let reservation_change = change(available, claim.fee_sats)?;
    change(available, fees)?;
    let nonce = reservation::nonce(owner_key.clone(), &name_hash);
    let commitment: Hash = reservation::commitment(&nonce, &name_hash).into();
    let reservation_tx = unsigned(
        &inputs,
        vec![
            value_output(owner, reservation_change),
            Output::new(owner, OutputContent::BitNameReservation),
        ],
        Some(TxData::BitNameReservation { commitment }),
    );
    let reservation_txid = reservation_tx.txid();
    let reservation = authorize(&inputs, reservation_tx)?;

    let owner_inputs: Vec<Input> = (0..2)
        .map(|vout| Input {
            outpoint: OutPoint::Regular {
                txid: reservation_txid,
                vout,
            },
            address: owner,
            key: owner_key.clone(),
        })
        .collect();
    let registration_change = reservation_change - claim.fee_sats;
    let mut outputs = Vec::with_capacity(2);
    if registration_change > 0 {
        outputs.push(value_output(owner, registration_change));
    }
    outputs.push(Output::new(owner, OutputContent::BitName));
    let xpubkey = bip32::derive_encryption_xpubkey(seed.as_slice(), claim.key_index)?;
    let registration_tx = unsigned(
        &owner_inputs,
        outputs,
        Some(TxData::BitNameRegistration {
            name_hash: BitName(name_hash),
            revealed_nonce: nonce,
            bitname_data: Box::new(MutableBitNameData {
                xpubkey: Some(xpubkey),
                paymail_fee_sats: claim.paymail_fee_sats,
                ..Default::default()
            }),
        }),
    );
    let registration = authorize(&owner_inputs, registration_tx)?;
    Ok(Claimed {
        name_hash,
        reservation,
        registration,
    })
}

/// A change of one field of the data of a name.
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum FieldUpdate<T> {
    #[default]
    Retain,
    Delete,
    Set(T),
}

impl<T> FieldUpdate<T> {
    fn map<U>(self, f: impl FnOnce(T) -> Result<U, Error>) -> Result<Update<U>, Error> {
        Ok(match self {
            Self::Retain => Update::Retain,
            Self::Delete => Update::Delete,
            Self::Set(value) => Update::Set(f(value)?),
        })
    }
}

#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DataUpdate {
    /// 32 bytes.
    #[serde(default)]
    pub commitment: FieldUpdate<serde_bytes::ByteBuf>,
    /// "a.b.c.d:port".
    #[serde(default)]
    pub socket_addr_v4: FieldUpdate<String>,
    /// "[addr]:port".
    #[serde(default)]
    pub socket_addr_v6: FieldUpdate<String>,
    /// 64 bytes, as `encryption_xpubkey` returns them.
    #[serde(default)]
    pub encryption_xpubkey: FieldUpdate<serde_bytes::ByteBuf>,
    #[serde(default)]
    pub paymail_fee_sats: FieldUpdate<u64>,
}

impl DataUpdate {
    fn into_updates(self) -> Result<BitNameDataUpdates, Error> {
        Ok(BitNameDataUpdates {
            commitment: self
                .commitment
                .map(|b| Ok(Hash::from(hash32("commitment", &b)?)))?,
            socket_addr_v4: self
                .socket_addr_v4
                .map(|s| SocketAddrV4::from_str(&s).map_err(|_| Error::BitNamesSocketAddr(s)))?,
            socket_addr_v6: self
                .socket_addr_v6
                .map(|s| SocketAddrV6::from_str(&s).map_err(|_| Error::BitNamesSocketAddr(s)))?,
            xpubkey: self.encryption_xpubkey.map(|b| parse_xpubkey(&b))?,
            paymail_fee_sats: self.paymail_fee_sats.map(Ok)?,
        })
    }
}

/// Signed update of the data of the name in `name_utxo`. The name stays at its address.
/// `utxos` pay the fee, and the change goes to `change_address`.
pub fn update(
    seed: &Seed,
    name_utxo: &NameUtxo,
    utxos: &[Utxo],
    data: DataUpdate,
    fee_sats: u64,
    change_address: &[u8],
) -> Result<AuthorizedTransaction, Error> {
    let name = input(
        signing_key(seed, name_utxo.key_index)?,
        0,
        &name_utxo.outpoint,
        &name_utxo.address,
    )?;
    let owner = name.address;
    let (values, available) = value_inputs(seed, utxos)?;
    let change_sats = change(available, fee_sats)?;
    let mut inputs = vec![name];
    inputs.extend(values);
    let mut outputs = vec![Output::new(owner, OutputContent::BitName)];
    if change_sats > 0 {
        outputs.push(value_output(
            parse_address_bytes(change_address)?,
            change_sats,
        ));
    }
    let updates = data.into_updates()?;
    authorize(
        &inputs,
        unsigned(
            &inputs,
            outputs,
            Some(TxData::BitNameUpdate(Box::new(updates))),
        ),
    )
}

/// ECIES ciphertext of `plaintext` for the encryption key in `recipient_xpubkey`.
pub fn encrypt(recipient_xpubkey: &[u8], plaintext: &[u8]) -> Result<Vec<u8>, Error> {
    let xpk = parse_xpubkey(recipient_xpubkey)?;
    ecies::encrypt(rand::rng(), &xpk.pubkey, plaintext).map_err(|_| Error::BitNamesEncrypt)
}

/// Plaintext of an ECIES ciphertext for the encryption key of `key_index`.
pub fn decrypt(seed: &Seed, key_index: u32, ciphertext: &[u8]) -> Result<Vec<u8>, Error> {
    let secret = bip32::derive_encryption_secret_key(seed.as_slice(), key_index)?;
    ecies::decrypt(&secret, ciphertext).map_err(|_| Error::BitNamesDecrypt)
}

/// The 32-byte encryption secret of `key_index`. It decrypts messages and cannot spend.
pub fn encryption_secret(seed: &Seed, key_index: u32) -> Result<[u8; 32], Error> {
    Ok(bip32::derive_encryption_secret_key(seed.as_slice(), key_index)?.to_bytes())
}

/// Plaintext of an ECIES ciphertext for a secret from `encryption_secret`.
pub fn decrypt_with(secret: &[u8], ciphertext: &[u8]) -> Result<Vec<u8>, Error> {
    let bytes: [u8; 32] = secret.try_into().map_err(|_| Error::BitNamesDecrypt)?;
    let secret = Option::<SecretKey>::from(SecretKey::from_canonical_bytes(bytes))
        .ok_or(Error::BitNamesDecrypt)?;
    ecies::decrypt(&secret, ciphertext).map_err(|_| Error::BitNamesDecrypt)
}

/// Signs `msg` with transaction key `key_index`. Returns the JSON of the
/// `Authorization`, as the node RPC `sign_arbitrary_msg_as_addr` gives it.
pub fn sign_message(keys: &impl KeySource, key_index: u32, msg: &str) -> Result<Vec<u8>, Error> {
    let key = keys.signing_key(key_index)?;
    let auth = Authorization {
        verifying_key: VerifyingKey::from(&key),
        signature: authorization::sign(
            rand::rng(),
            &key,
            authorization::Dst::Arbitrary,
            msg.as_bytes(),
        ),
    };
    serde_json::to_vec(&auth).map_err(|_| Error::BitNamesSignature)
}

/// The address that signed `msg`, for the `Authorization` JSON `auth`.
pub fn verify_message(auth: &[u8], msg: &str) -> Result<Address, Error> {
    let auth: Authorization = serde_json::from_slice(auth).map_err(|_| Error::BitNamesSignature)?;
    if !authorization::verify(
        &auth.signature,
        &auth.verifying_key,
        authorization::Dst::Arbitrary,
        msg.as_bytes(),
    ) {
        return Err(Error::BitNamesSignature);
    }
    Ok(authorization::get_address(auth.verifying_key))
}

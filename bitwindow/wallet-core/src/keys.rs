use std::str::FromStr as _;

use bitcoin::{
    NetworkKind,
    bip32::{ChildNumber, DerivationPath, Fingerprint, Xpriv, Xpub},
    secp256k1::{All, Secp256k1},
};
use miniscript::{
    DefiniteDescriptorKey, Descriptor,
    descriptor::{DescriptorPublicKey, DescriptorXKey, Wildcard},
};
use prost::Message as _;
use zeroize::Zeroizing;

use crate::{
    Error,
    network::Network,
    proto::{WalletKind, WalletSeed, WalletView},
};

const PURPOSE: u32 = 84;
const ENTROPY_12_WORDS: usize = 16;
const ENTROPY_24_WORDS: usize = 32;

pub type Seed = Zeroizing<[u8; 64]>;

pub fn mnemonic_generate(words: u32) -> Result<String, Error> {
    let mut entropy = Zeroizing::new([0u8; ENTROPY_24_WORDS]);
    let len = match words {
        12 => ENTROPY_12_WORDS,
        24 => ENTROPY_24_WORDS,
        _ => return Err(Error::WordCount(words)),
    };
    getrandom::fill(&mut entropy[..len]).map_err(|_| Error::Random)?;
    let mnemonic = bip39::Mnemonic::from_entropy(&entropy[..len])?;
    Ok(mnemonic.to_string())
}

pub fn mnemonic_from_entropy(entropy: &[u8]) -> Result<String, Error> {
    if entropy.len() != ENTROPY_12_WORDS && entropy.len() != ENTROPY_24_WORDS {
        return Err(Error::EntropyLength(entropy.len()));
    }
    Ok(bip39::Mnemonic::from_entropy(entropy)?.to_string())
}

pub fn mnemonic_validate(mnemonic: &str) -> Result<(), Error> {
    bip39::Mnemonic::parse(mnemonic)?;
    Ok(())
}

pub fn seed_from_mnemonic(mnemonic: &str, passphrase: &str) -> Result<Seed, Error> {
    let mnemonic = bip39::Mnemonic::parse(mnemonic)?;
    Ok(Zeroizing::new(mnemonic.to_seed(passphrase)))
}

/// BIP39 seed of a `WalletSeed` message.
pub fn seed_from_wallet_seed(wallet_seed: &[u8]) -> Result<Seed, Error> {
    let wallet_seed = WalletSeed::decode(wallet_seed)?;
    seed_from_mnemonic(&wallet_seed.mnemonic, &wallet_seed.passphrase)
}

/// Master key that erases its secret on drop.
pub struct Master(Xpriv);

impl Master {
    pub fn new(seed: &Seed) -> Result<Self, Error> {
        Ok(Self(Xpriv::new_master(NetworkKind::Main, seed.as_slice())?))
    }

    pub fn fingerprint(&self, secp: &Secp256k1<All>) -> Fingerprint {
        self.0.fingerprint(secp)
    }

    pub fn derive(
        &self,
        secp: &Secp256k1<All>,
        path: &DerivationPath,
    ) -> Result<SecretXpriv, Error> {
        Ok(SecretXpriv(self.0.derive_priv(secp, path)?))
    }
}

impl Drop for Master {
    fn drop(&mut self) {
        self.0.private_key.non_secure_erase();
    }
}

/// Derived key that erases its secret on drop.
pub struct SecretXpriv(pub Xpriv);

impl Drop for SecretXpriv {
    fn drop(&mut self) {
        self.0.private_key.non_secure_erase();
    }
}

pub fn account_path(network: Network) -> DerivationPath {
    DerivationPath::from(vec![
        ChildNumber::Hardened { index: PURPOSE },
        ChildNumber::Hardened {
            index: network.coin_type(),
        },
        ChildNumber::Hardened { index: 0 },
    ])
}

/// The BIP84 account of a wallet view.
pub struct Account {
    pub network: Network,
    key: DescriptorXKey<Xpub>,
}

impl Account {
    pub fn from_view(view: &WalletView) -> Result<Self, Error> {
        let network = Network::parse(&view.network)?;
        let key =
            DescriptorPublicKey::from_str(&view.l1_account_xpub).map_err(Error::AccountXpub)?;
        let DescriptorPublicKey::XPub(key) = key else {
            return Err(Error::AccountKey);
        };
        if !key.derivation_path.is_empty() || key.wildcard != Wildcard::None {
            return Err(Error::AccountKey);
        }
        let want_kind = NetworkKind::from(network.bitcoin());
        if key.xkey.network != want_kind {
            return Err(Error::AccountKeyNetwork);
        }
        if let Some((_, path)) = &key.origin
            && *path != account_path(network)
        {
            return Err(Error::AccountPath {
                coin_type: network.coin_type(),
            });
        }
        Ok(Self { network, key })
    }

    /// The site account of this wallet at `path`, from its `[fingerprint/path]xpub`.
    pub fn site(&self, site_xpub: &str, path: &DerivationPath) -> Result<Self, Error> {
        let key = DescriptorPublicKey::from_str(site_xpub).map_err(Error::AccountXpub)?;
        let DescriptorPublicKey::XPub(key) = key else {
            return Err(Error::AccountKey);
        };
        if !key.derivation_path.is_empty() || key.wildcard != Wildcard::None {
            return Err(Error::AccountKey);
        }
        if key.xkey.network != self.key.xkey.network {
            return Err(Error::AccountKeyNetwork);
        }
        let Some((fingerprint, key_path)) = &key.origin else {
            return Err(Error::SiteAccountPath);
        };
        if key_path != path {
            return Err(Error::SiteAccountPath);
        }
        if let Some((wallet_fingerprint, _)) = &self.key.origin
            && fingerprint != wallet_fingerprint
        {
            return Err(Error::SiteAccountWallet);
        }
        Ok(Self {
            network: self.network,
            key,
        })
    }

    pub fn from_view_bytes(view: &[u8]) -> Result<Self, Error> {
        Self::from_view(&WalletView::decode(view)?)
    }

    pub fn from_master(
        secp: &Secp256k1<All>,
        master: &Master,
        network: Network,
    ) -> Result<Self, Error> {
        Self::from_master_path(secp, master, network, account_path(network))
    }

    pub fn from_master_path(
        secp: &Secp256k1<All>,
        master: &Master,
        network: Network,
        path: DerivationPath,
    ) -> Result<Self, Error> {
        let account = master.derive(secp, &path)?;
        Ok(Self {
            network,
            key: DescriptorXKey {
                origin: Some((master.fingerprint(secp), path)),
                xkey: Xpub {
                    network: network.bitcoin().into(),
                    ..Xpub::from_priv(secp, &account.0)
                },
                derivation_path: DerivationPath::default(),
                wildcard: Wildcard::None,
            },
        })
    }

    /// True if `master` holds the keys of this account.
    pub fn matches_master(&self, secp: &Secp256k1<All>, master: &Master) -> Result<bool, Error> {
        let own = Self::from_master(secp, master, self.network)?;
        Ok(own.key.xkey.public_key == self.key.xkey.public_key
            && own.key.xkey.chain_code == self.key.xkey.chain_code)
    }

    /// `[fingerprint/path]xpub`, the form `WalletView.l1_account_xpub` holds.
    pub fn xpub_with_origin(&self) -> String {
        DescriptorPublicKey::XPub(self.key.clone()).to_string()
    }

    /// The wpkh descriptor of one address.
    pub fn descriptor(
        &self,
        change: bool,
        index: u32,
    ) -> Result<Descriptor<DefiniteDescriptorKey>, Error> {
        let mut key = self.key.clone();
        key.derivation_path = DerivationPath::from(vec![ChildNumber::Normal {
            index: u32::from(change),
        }]);
        key.wildcard = Wildcard::Unhardened;
        let descriptor = Descriptor::new_wpkh(DescriptorPublicKey::XPub(key))?;
        Ok(descriptor.at_derivation_index(index)?)
    }

    pub fn address(&self, change: bool, index: u32) -> Result<bitcoin::Address, Error> {
        Ok(self
            .descriptor(change, index)?
            .address(self.network.bitcoin())?)
    }
}

/// `WalletView` of a new or restored wallet, with `thunder_count` Thunder addresses.
pub fn wallet_view_from_seed(
    mnemonic: &str,
    passphrase: &str,
    network: Network,
    thunder_count: u32,
) -> Result<WalletView, Error> {
    let seed = seed_from_mnemonic(mnemonic, passphrase)?;
    let secp = Secp256k1::new();
    let master = Master::new(&seed)?;
    let account = Account::from_master(&secp, &master, network)?;
    let thunder_addresses = (0..thunder_count)
        .map(|position| Ok(crate::thunder::address(&seed, position)?.0.to_vec()))
        .collect::<Result<Vec<_>, Error>>()?;
    Ok(WalletView {
        name: String::new(),
        kind: WalletKind::Keys.into(),
        network: network.id().to_owned(),
        l1_account_xpub: account.xpub_with_origin(),
        thunder_addresses,
        created_at: None,
        coinshift_addresses: Vec::new(),
    })
}

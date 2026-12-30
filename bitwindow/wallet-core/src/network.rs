use bitcoin::absolute::LockTime;

use crate::Error;

include!(concat!(env!("OUT_DIR"), "/catalog.rs"));

/// A catalog network that the browser wallet supports.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Network {
    Signet,
    Regtest,
    ECash,
}

impl Network {
    pub fn parse(id: &str) -> Result<Self, Error> {
        match id {
            "signet" => Ok(Self::Signet),
            "regtest" => Ok(Self::Regtest),
            "ecash" => Ok(Self::ECash),
            _ => Err(Error::Network(id.to_owned())),
        }
    }

    pub fn id(self) -> &'static str {
        match self {
            Self::Signet => "signet",
            Self::Regtest => "regtest",
            Self::ECash => "ecash",
        }
    }

    /// Address encoding. eCash runs on mainnet params.
    pub fn bitcoin(self) -> bitcoin::Network {
        match self {
            Self::Signet => bitcoin::Network::Signet,
            Self::Regtest => bitcoin::Network::Regtest,
            Self::ECash => bitcoin::Network::Bitcoin,
        }
    }

    /// BIP44 coin type.
    pub fn coin_type(self) -> u32 {
        match self {
            Self::Signet | Self::Regtest => 1,
            Self::ECash => 0,
        }
    }

    /// nLockTime of a new L1 transaction: the catalog `replay_lock_time` on eCash, else zero.
    pub fn lock_time(self) -> LockTime {
        match self {
            Self::ECash => LockTime::from_consensus(ECASH_REPLAY_LOCK_TIME),
            Self::Signet | Self::Regtest => LockTime::ZERO,
        }
    }
}

use crate::Error;

const OP_NOP5: u8 = 0xb4;
const OP_NOP8: u8 = 0xb7;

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

    /// The opcode the enforcer reads as OP_DRIVECHAIN: OP_NOP8 on eCash, OP_NOP5 on Bitcoin.
    pub fn op_drivechain(self) -> u8 {
        match self {
            Self::ECash => OP_NOP8,
            Self::Signet | Self::Regtest => OP_NOP5,
        }
    }
}
